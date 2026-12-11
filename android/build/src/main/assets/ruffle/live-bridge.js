(function () {
  "use strict";

  document.documentElement.classList.add("dld-game-only");

  var flashRequestCache = {};

  function getMainPlayer() {
    return document.getElementById("PetFunFight")
      || document.querySelector("#petmainswf ruffle-player")
      || document.querySelector("ruffle-player");
  }

  function getRuffleApi() {
    if (window.__dldRuffleApi) {
      return window.__dldRuffleApi;
    }
    var player = getMainPlayer();
    if (player && typeof player.ruffle === "function") {
      window.__dldRuffleApi = player.ruffle();
      return window.__dldRuffleApi;
    }
    return player;
  }

  window.__dldFlashUrlLoader = function (url, time) {
    var target = String(url || "");
    console.log("DLD_FLASH_URL_START", target, time);
    if (target.indexOf("//") === 0) {
      target = window.location.protocol + target;
    }
    if (!flashRequestCache[target]) {
      flashRequestCache[target] = window.fetch(target, {
        credentials: "include",
        cache: "no-store",
      })
        .then(function (response) {
          if (!response.ok) throw new Error("HTTP " + response.status);
          return response.arrayBuffer();
        })
        .then(function (buffer) {
          var text = new TextDecoder("gbk").decode(buffer);
          return JSON.parse(text);
        });
    }
    flashRequestCache[target]
      .then(function (data) {
        return new Promise(function (resolve, reject) {
          var attempts = 0;
          function sendToFlash() {
            attempts += 1;
            var player = getMainPlayer();
            var api = getRuffleApi();
            var callableApi = api && typeof api.callExternalInterface === "function"
              ? api
              : null;
            if (callableApi) {
              callableApi.callExternalInterface("OnFlashURLLoader", data, time);
              console.log("DLD_FLASH_URL_OK", target, attempts);
              resolve();
              return;
            }
            if (player && typeof player.OnFlashURLLoader === "function") {
              player.OnFlashURLLoader(data, time);
              console.log("DLD_FLASH_URL_OK_DIRECT", target, attempts);
              resolve();
              return;
            }
            if (attempts === 1 || attempts % 10 === 0) {
              console.log(
                "DLD_RUFFLE_API_WAIT",
                attempts,
                player ? player.tagName : "missing",
                player ? player.id : "",
                api ? typeof api.callExternalInterface : "no-api"
              );
            }
            if (attempts >= 60) {
              reject(new Error("Ruffle API is not ready"));
              return;
            }
            window.setTimeout(sendToFlash, 250);
          }
          sendToFlash();
        });
      })
      .catch(function (error) {
        delete flashRequestCache[target];
        console.warn("DLD_FLASH_URL_FAILED", target, String(error));
      });
  };
  window.FlashURLLoader = window.__dldFlashUrlLoader;

  function applyGameView() {
    var game = document.getElementById("petmainswf");
    var gameOnly = document.documentElement.classList.contains("dld-game-only");
    if (!game) {
      return gameOnly;
    }
    if (gameOnly) {
      var viewportWidth = Math.max(320, window.innerWidth || 1000);
      var scale = Math.min(2.5, Math.max(1.25, viewportWidth / 424));
      game.style.transform = "scale(" + scale + ")";
      game.style.transformOrigin = "top left";
      var player = getMainPlayer();
      if (player) {
        player.style.width = "424px";
        player.style.height = "254px";
      }
      window.scrollTo(0, 0);
    } else {
      game.style.transform = "";
      var fullPlayer = getMainPlayer();
      if (fullPlayer) {
        fullPlayer.style.width = "530px";
        fullPlayer.style.height = "318px";
      }
    }
    return gameOnly;
  }

  function makeSecondaryStub(id) {
    if (window[id]) {
      return;
    }
    window[id] = new Proxy({ id: id, style: {} }, {
      get: function (target, property) {
        if (property in target) {
          return target[property];
        }
        return function () {};
      },
      set: function (target, property, value) {
        target[property] = value;
        return true;
      },
    });
  }

  function patchLiveSwfFactory() {
    if (typeof window.swf !== "function" || window.swf.__dldMainOnly) {
      return;
    }
    var patched = function (swfUrl, swfId, width, height, containerId) {
      if (swfId && swfId !== "PetFunFight") {
        makeSecondaryStub(swfId);
        return;
      }
      if (!window.RufflePlayer) {
        throw new Error("RufflePlayer is not available");
      }
      var container = document.getElementById(containerId);
      if (!container) {
        throw new Error("Missing SWF container: " + containerId);
      }
      var player = window.RufflePlayer.newest().createPlayer();
      player.id = swfId || "PetFunFight";
      player.style.display = "block";
      player.style.width = "424px";
      player.style.height = "254px";
      player.style.background = "#000";
      container.replaceChildren(player);
      window.PetFunFight = player;
      try {
        window.__dldRuffleApi = player.ruffle();
      } catch (error) {
        console.warn("DLD_RUFFLE_HANDLE_FAILED", String(error));
      }
      player.load({
        url: String(swfUrl),
        allowScriptAccess: true,
        allowNetworking: "all",
        quality: "low",
        wmode: "opaque",
        preferredRenderer: "wgpu-webgl",
        frameRate: 30,
        parameters: { wherefrom: "31" },
      })
        .then(function () {
          window.__dldRuffleApi = player.ruffle();
          console.log("DLD_MAIN_SWF_LOADED");
          applyGameView();
        })
        .catch(function (error) {
          console.warn("DLD_MAIN_SWF_FAILED", String(error));
        });
      return player;
    };
    patched.__dldMainOnly = true;
    window.swf = patched;
  }

  function patchPageReloadLoop() {
    if (typeof window.flashreload === "function"
        && !window.flashreload.__dldDisabledReload) {
      var disabledReload = function () {
        console.warn("DLD_FLASH_RELOAD_BLOCKED");
      };
      disabledReload.__dldDisabledReload = true;
      window.flashreload = disabledReload;
    }
    if (typeof window.checkSwf === "function" && !window.checkSwf.__dldDisabledCheck) {
      var disabledCheck = function () {};
      disabledCheck.__dldDisabledCheck = true;
      window.checkSwf = disabledCheck;
    }
    console.log(
      "DLD_PAGE_PATCH",
      typeof window.flashreload,
      typeof window.checkSwf
    );
    window.FlashURLLoader = window.__dldFlashUrlLoader;
    console.log("DLD_FLASH_LOADER_PATCHED", typeof window.FlashURLLoader);
  }

  function startAutomationBattleWatcher() {
    if (window.__dldBattleWatcherStarted) {
      return;
    }
    var qq = typeof window.getCookie === "function"
      ? window.getCookie("newuin")
      : "";
    if (!qq) {
      window.setTimeout(startAutomationBattleWatcher, 1000);
      return;
    }
    window.__dldBattleWatcherStarted = true;
    var storageKey = "dld-live-last-" + qq;
    var lastReplayId = window.sessionStorage.getItem(storageKey) || "";

    function recordWasAlreadyRendered(replayId) {
      try {
        return window.happyfight && window.happyfight.replayurl === replayId;
      } catch (error) {
        return false;
      }
    }

    function setLastReplay(replayId) {
      lastReplayId = replayId;
      window.sessionStorage.setItem(storageKey, replayId);
    }

    function playLatestBattle(replayId) {
      if (!window.DldReplay || typeof window.DldReplay.fetchUrl !== "function") {
        return false;
      }
      var path = "/cgi-bin/petpk?cmd=viewother&id=" + encodeURIComponent(replayId);
      var text = window.DldReplay.fetchUrl(path);
      var record = JSON.parse(text);
      if (String(record.result) !== "0") {
        return false;
      }
      var swf = typeof window.getSwfInstance === "function"
        ? window.getSwfInstance("PetFunFight")
        : window.PetFunFight;
      if (!swf) {
        return false;
      }
      try {
        swf.setFightData(record);
      } catch (error) {
        return false;
      }
      try {
        window.happyfight.replayurl = replayId;
      } catch (error) {
        // The live game can be rendered even if the surrounding page has no state yet.
      }
      console.log("DLD_LIVE_BATTLE", replayId);
      return true;
    }

    function poll() {
      if (typeof window.fetch !== "function") {
        window.setTimeout(poll, 1500);
        return;
      }
      var url = "/cgi-bin/petpk?cmd=view&kind=2&sub=1&selfuin="
        + encodeURIComponent(qq)
        + "&_dld=" + Date.now();
      window.fetch(url, { credentials: "include", cache: "no-store" })
        .then(function (response) {
          if (!response.ok) throw new Error("HTTP " + response.status);
          return response.arrayBuffer();
        })
        .then(function (buffer) {
          var text = new TextDecoder("gbk").decode(buffer);
          return JSON.parse(text);
        })
        .then(function (data) {
          var first = (data && data.info || []).find(function (item) {
            return item && item.url;
          });
          if (first && data.result === "0") {
            if (!lastReplayId) {
              setLastReplay(first.url);
            } else if (first.url !== lastReplayId) {
              if (recordWasAlreadyRendered(first.url)) {
                setLastReplay(first.url);
              } else if (playLatestBattle(first.url)) {
                setLastReplay(first.url);
              }
            }
          }
          window.setTimeout(poll, 1500);
        })
        .catch(function (error) {
          console.warn("DLD_LIVE_POLL_FAILED", String(error));
          window.setTimeout(poll, 3000);
        });
    }

    window.setTimeout(poll, 3500);
  }

  window.dldApplyLiveGameView = applyGameView;
  window.dldToggleLiveView = function () {
    document.documentElement.classList.toggle("dld-game-only");
    return applyGameView();
  };

  document.addEventListener("DOMContentLoaded", function () {
    patchLiveSwfFactory();
    patchPageReloadLoop();
    startAutomationBattleWatcher();
    applyGameView();
    var attempts = 0;
    var timer = window.setInterval(function () {
      attempts += 1;
      if (document.getElementById("petmainswf") || attempts >= 40) {
        window.clearInterval(timer);
        applyGameView();
      }
    }, 250);
  }, { once: true });

  window.addEventListener("load", applyGameView, { once: true });
}());
