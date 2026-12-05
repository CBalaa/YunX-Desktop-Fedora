-- YunX ↔ Noctalia 常驻桥：定期拉取 `yunxctl status --format tsv`，缓存到插件共享状态，供面板/部件显示。
-- 依赖：yunxctl 在 PATH（RPM 安装到 /usr/bin/yunxctl）。

local function publish(line)
  noctalia.state.set("yunx.latest", line)
end

function onEnable()
  if not noctalia.commandExists("yunxctl") then
    noctalia.log("[yunx] 未找到 yunxctl，插件将只显示离线状态")
  end
end

function update()
  local ms = noctalia.getConfig("refresh_ms") or 1000
  noctalia.setUpdateInterval(ms)
  noctalia.runAsync("yunxctl status --format tsv", function(result)
    if type(result) == "table" and type(result.stdout) == "string" and result.stdout ~= "" then
      publish(result.stdout)
    end
  end)
end

function onIpc(event, payload)
  if event == "state" then
    publish(payload)
    return "ok"
  end
  return "error: unknown event"
end

function onExit(signal, reason)
  noctalia.log("[yunx] bridge exit signal=" .. tostring(signal) .. " reason=" .. tostring(reason))
end
