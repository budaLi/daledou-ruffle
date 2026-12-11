from pathlib import Path
import re


SETTINGS = Path.home() / "AppData" / "Roaming" / "Godot" / "editor_settings-4.5.tres"
JAVA_SDK = "D:/software/Java"
ANDROID_SDK = "D:/software/AndroidSdk"


def replace_setting(text: str, key: str, value: str) -> str:
    pattern = rf'(?m)^{re.escape(key)}\s*=\s*.*$'
    replacement = f'{key} = "{value}"'
    updated, count = re.subn(pattern, replacement, text)
    if count != 1:
        raise RuntimeError(f"Expected one {key} entry, found {count}")
    return updated


def upsert_setting(text: str, key: str, value: str) -> str:
    pattern = rf'(?m)^{re.escape(key)}\s*=\s*.*$'
    replacement = f'{key} = "{value}"'
    updated, count = re.subn(pattern, replacement, text)
    if count == 0:
        return text.rstrip() + f'\n{replacement}\n'
    return updated


def main() -> None:
    if not SETTINGS.exists():
        raise RuntimeError(f"Godot editor settings not found: {SETTINGS}")
    text = SETTINGS.read_text(encoding="utf-8")
    original = text
    text = replace_setting(text, "export/android/java_sdk_path", JAVA_SDK)
    text = replace_setting(text, "export/android/android_sdk_path", ANDROID_SDK)
    text = upsert_setting(text, "export/android/debug_keystore_user", "androiddebugkey")
    if text != original:
        SETTINGS.write_text(text, encoding="utf-8")
    print(f"Updated Godot Android paths in {SETTINGS}")


if __name__ == "__main__":
    main()

