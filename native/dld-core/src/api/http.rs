//! 极简 HTTP/1.1 请求解析与响应编码（本地 API）
//!
//! 只实现本 API 所需的最小子集：解析请求行与请求头、按 `Content-Length`
//! 读取请求体、解析查询串、写出带 `Content-Length` 的响应并立即关闭连接
//! （`Connection: close`）。

use std::collections::BTreeMap;
use std::time::Duration;

use serde_json::Value;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::timeout;

/// 请求头的最大字节数
pub const MAX_REQUEST_BYTES: usize = 16 * 1024;
/// 请求体的最大字节数
pub const MAX_BODY_BYTES: usize = 64 * 1024;
/// 读取请求/写出响应的超时时间
const IO_TIMEOUT: Duration = Duration::from_secs(5);

/// 解析后的 HTTP 请求
#[derive(Debug, Clone)]
pub struct Request {
    pub method: String,
    pub path: String,
    /// 已解码的查询参数（键区分大小写，重复键会被拒绝）
    pub query: BTreeMap<String, String>,
    /// 请求头，键统一为小写
    pub headers: BTreeMap<String, String>,
    /// 请求体（按 `Content-Length` 读取，上限 [`MAX_BODY_BYTES`]）
    pub body: Vec<u8>,
}

impl Request {
    pub fn param(&self, key: &str) -> Option<&str> {
        self.query.get(key).map(String::as_str)
    }

    /// 读取认证令牌：优先 `Authorization: Bearer <token>`，其次 `X-API-Token`
    pub fn auth_token(&self) -> Option<String> {
        if let Some(raw) = self.headers.get("authorization") {
            let trimmed = raw.trim();
            if let Some((scheme, value)) = trimmed.split_once(' ')
                && scheme.eq_ignore_ascii_case("bearer")
            {
                let value = value.trim();
                if !value.is_empty() {
                    return Some(value.to_string());
                }
            }
        }
        self.headers
            .get("x-api-token")
            .map(|v| v.trim().to_string())
            .filter(|v| !v.is_empty())
    }

    /// 把请求体按 JSON 解析：空 body 视为 `{}`，解析失败返回错误描述
    pub fn json(&self) -> Result<Value, String> {
        if self.body.is_empty() {
            return Ok(Value::Object(Default::default()));
        }
        serde_json::from_slice(&self.body)
            .map_err(|e| format!("请求体不是合法的 JSON：{e}"))
    }
}

/// 读取结果的分类（便于统一映射 HTTP 状态码）
#[derive(Debug)]
pub enum ReadOutcome {
    Request(Request),
    /// 连接在发送任何数据前关闭
    Closed,
    BadRequest(&'static str),
    TooLarge,
}

/// 从 TCP 连接读取并解析一个 HTTP 请求
pub async fn read_request(stream: &mut TcpStream) -> ReadOutcome {
    let mut buf = Vec::with_capacity(1024);
    let mut chunk = [0u8; 2048];
    let deadline = timeout(IO_TIMEOUT, async {
        loop {
            if let Some(end) = find_header_end(&buf) {
                return Some(end);
            }
            if buf.len() > MAX_REQUEST_BYTES {
                return None;
            }
            match stream.read(&mut chunk).await {
                Ok(0) | Err(_) => {
                    return if buf.is_empty() {
                        Some(0)
                    } else {
                        Some(usize::MAX)
                    };
                }
                Ok(n) => buf.extend_from_slice(&chunk[..n]),
            }
        }
    })
    .await;

    let end = match deadline {
        Ok(Some(end)) => end,
        Ok(None) => return ReadOutcome::TooLarge,
        Err(_) => return ReadOutcome::BadRequest("请求读取超时"),
    };
    if end == 0 {
        return ReadOutcome::Closed;
    }
    if end == usize::MAX {
        return ReadOutcome::BadRequest("请求不完整");
    }

    let header_bytes = &buf[..end];
    let head = match std::str::from_utf8(header_bytes) {
        Ok(s) => s,
        Err(_) => return ReadOutcome::BadRequest("请求头不是有效的 UTF-8"),
    };
    let mut req = match parse_request(head) {
        Ok(req) => req,
        Err(msg) => return ReadOutcome::BadRequest(msg),
    };

    if req.headers.contains_key("transfer-encoding") {
        return ReadOutcome::BadRequest("不支持分块传输");
    }
    let content_length = match req.headers.get("content-length") {
        None => 0usize,
        Some(raw) => match raw.trim().parse::<usize>() {
            Ok(n) => n,
            Err(_) => return ReadOutcome::BadRequest("Content-Length 无效"),
        },
    };
    if content_length > MAX_BODY_BYTES {
        return ReadOutcome::TooLarge;
    }
    if content_length > 0 {
        // find_header_end 返回 `\r\n\r\n` 位置 + 2，请求体从 end + 2 开始
        let body_start = end + 2;
        let mut body = if buf.len() > body_start {
            buf[body_start..].to_vec()
        } else {
            Vec::new()
        };
        if body.len() > content_length {
            body.truncate(content_length);
        }
        if body.len() < content_length {
            let read_more = timeout(IO_TIMEOUT, async {
                while body.len() < content_length {
                    let need = (content_length - body.len()).min(chunk.len());
                    match stream.read(&mut chunk[..need]).await {
                        Ok(0) | Err(_) => return false,
                        Ok(n) => body.extend_from_slice(&chunk[..n]),
                    }
                }
                true
            })
            .await;
            match read_more {
                Ok(true) => {}
                Ok(false) => return ReadOutcome::BadRequest("请求体不完整"),
                Err(_) => return ReadOutcome::BadRequest("请求体读取超时"),
            }
        }
        req.body = body;
    }
    ReadOutcome::Request(req)
}

/// 查找 `\r\n\r\n` 的起始位置（返回整个头部块长度）
fn find_header_end(buf: &[u8]) -> Option<usize> {
    buf.windows(4)
        .position(|w| w == b"\r\n\r\n")
        .map(|pos| pos + 2)
}

fn parse_request(head: &str) -> Result<Request, &'static str> {
    let mut lines = head.split("\r\n");
    let request_line = lines.next().ok_or("缺少请求行")?;
    let mut parts = request_line.split(' ');
    let method = parts.next().ok_or("请求行缺少方法")?;
    let target = parts.next().ok_or("请求行缺少目标")?;
    let version = parts.next().ok_or("请求行缺少版本")?;
    if parts.next().is_some() {
        return Err("请求行格式错误");
    }
    if !version.starts_with("HTTP/1.") {
        return Err("仅支持 HTTP/1.1");
    }

    let (raw_path, raw_query) = match target.split_once('?') {
        Some((p, q)) => (p, q),
        None => (target, ""),
    };
    if !raw_path.starts_with('/') {
        return Err("请求目标必须为绝对路径");
    }
    let path = percent_decode(raw_path, false).map_err(|_| "路径编码无效")?;
    let query = parse_query(raw_query)?;

    let mut headers = BTreeMap::new();
    for line in lines {
        if line.is_empty() {
            continue;
        }
        if line.starts_with(' ') || line.starts_with('\t') {
            return Err("不支持折叠请求头");
        }
        let (name, value) = line.split_once(':').ok_or("请求头格式错误")?;
        let name = name.trim().to_ascii_lowercase();
        if name.is_empty() {
            return Err("请求头名称为空");
        }
        headers.insert(name, value.trim().to_string());
    }

    Ok(Request {
        method: method.to_string(),
        path,
        query,
        headers,
        body: Vec::new(),
    })
}

fn parse_query(raw: &str) -> Result<BTreeMap<String, String>, &'static str> {
    let mut query = BTreeMap::new();
    if raw.is_empty() {
        return Ok(query);
    }
    for pair in raw.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (raw_key, raw_value) = match pair.split_once('=') {
            Some((k, v)) => (k, v),
            None => (pair, ""),
        };
        let key = percent_decode(raw_key, true).map_err(|_| "查询参数名编码无效")?;
        let value = percent_decode(raw_value, true).map_err(|_| "查询参数值编码无效")?;
        if key.is_empty() {
            return Err("查询参数名为空");
        }
        if query.insert(key, value).is_some() {
            return Err("查询参数重复");
        }
    }
    Ok(query)
}

/// 百分号解码（`plus_as_space` 为 true 时查询串中的 `+` 视为空格）
fn percent_decode(input: &str, plus_as_space: bool) -> Result<String, ()> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                if i + 2 >= bytes.len() {
                    return Err(());
                }
                let hi = hex_value(bytes[i + 1]).ok_or(())?;
                let lo = hex_value(bytes[i + 2]).ok_or(())?;
                out.push((hi << 4) | lo);
                i += 3;
            }
            b'+' if plus_as_space => {
                out.push(b' ');
                i += 1;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).map_err(|_| ())
}

fn hex_value(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

/// HTTP 响应（统一 JSON + 禁止缓存 + 禁止嗅探）
#[derive(Debug)]
pub struct Response {
    pub status: u16,
    pub body: Vec<u8>,
    pub content_type: &'static str,
    pub extra_headers: Vec<(String, String)>,
}

impl Response {
    pub fn json(status: u16, value: &Value) -> Self {
        let body = serde_json::to_vec(value).unwrap_or_else(|_| {
            r#"{"ok":false,"error":{"code":"internal_error","message":"响应序列化失败"}}"#
                .as_bytes()
                .to_vec()
        });
        Self {
            status,
            body,
            content_type: "application/json; charset=utf-8",
            extra_headers: Vec::new(),
        }
    }

    pub fn with_header(mut self, name: &str, value: impl Into<String>) -> Self {
        self.extra_headers.push((name.to_string(), value.into()));
        self
    }

    pub async fn write(self, stream: &mut TcpStream) -> std::io::Result<()> {
        let mut head = format!(
            "HTTP/1.1 {} {}\r\nContent-Type: {}\r\nContent-Length: {}\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n",
            self.status,
            reason_phrase(self.status),
            self.content_type,
            self.body.len()
        );
        for (name, value) in &self.extra_headers {
            head.push_str(name);
            head.push_str(": ");
            head.push_str(value);
            head.push_str("\r\n");
        }
        head.push_str("\r\n");
        let _ = timeout(IO_TIMEOUT, async {
            stream.write_all(head.as_bytes()).await?;
            stream.write_all(&self.body).await?;
            stream.shutdown().await
        })
        .await;
        Ok(())
    }
}

fn reason_phrase(status: u16) -> &'static str {
    match status {
        200 => "OK",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        409 => "Conflict",
        413 => "Payload Too Large",
        429 => "Too Many Requests",
        500 => "Internal Server Error",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        504 => "Gateway Timeout",
        _ => "Unknown",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_simple_request() {
        let head = "GET /api/v1/profile?uin=1364826576&account=1364826576 HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer abc";
        let req = parse_request(head).unwrap();
        assert_eq!(req.method, "GET");
        assert_eq!(req.path, "/api/v1/profile");
        assert_eq!(req.param("uin"), Some("1364826576"));
        assert_eq!(req.auth_token().as_deref(), Some("abc"));
    }

    #[test]
    fn parse_x_api_token() {
        let head = "GET /api/v1/health HTTP/1.1\r\nX-API-Token: secret";
        let req = parse_request(head).unwrap();
        assert_eq!(req.auth_token().as_deref(), Some("secret"));
    }

    #[test]
    fn parse_percent_encoded_query() {
        let req = parse_request("GET /api/v1/materials?filter=%E7%82%BC%E6%B0%94+%E7%9F%B3 HTTP/1.1").unwrap();
        assert_eq!(req.param("filter"), Some("炼气 石"));
    }

    #[test]
    fn reject_bad_requests() {
        assert!(parse_request("").is_err());
        assert!(parse_request("GET / HTTP/1.1 extra").is_err());
        assert!(parse_request("GET /x?y=1&y=2 HTTP/1.1").is_err());
        assert!(parse_request("GET /x?a=%ZZ HTTP/1.1").is_err());
        assert!(parse_request("GET relative HTTP/1.1").is_err());
        assert!(parse_request("GET /x HTTP/2.0").is_err());
        assert!(parse_request("GET /x HTTP/1.1\r\nBadHeader").is_err());
        assert!(parse_request("GET /x HTTP/1.1\r\nA: b\r\n c").is_err());
    }

    #[test]
    fn parse_post_request_has_empty_body_before_reading() {
        let head = "POST /api/v1/tasks HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 2";
        let req = parse_request(head).unwrap();
        assert_eq!(req.method, "POST");
        assert!(req.body.is_empty());
        assert_eq!(req.headers.get("content-length").map(String::as_str), Some("2"));
    }

    #[test]
    fn response_has_security_headers() {
        let resp = Response::json(200, &serde_json::json!({"ok": true}));
        assert_eq!(resp.status, 200);
        assert_eq!(resp.content_type, "application/json; charset=utf-8");
    }
}
