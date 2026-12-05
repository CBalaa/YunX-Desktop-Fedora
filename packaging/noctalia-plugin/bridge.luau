-- YunX ↔ Noctalia 常驻桥（草案）：拉取 `yunxctl watch --format tsv`，缓存最后一行到 noctalia.state。
-- 依赖：yunxctl 在 PATH（RPM/脚本安装到 /usr/bin/yunxctl）。
-- 未在真实 Noctalia 上验证：脚本导出形式与启动时机以官方 example 插件为准（见 README）。

local function publish(line)
  noctalia.state["yunx.latest"] = line
end

function onEnable()
  if not noctalia.commandExists("yunxctl") then
    noctalia.log("[yunx] 未找到 yunxctl，插件将只显示离线状态")
  end
end

function update()
  local ms = noctalia.getConfig("refresh_ms") or 1000
  noctalia.setUpdateInterval(ms)
  noctalia.runAsync("yunxctl status --format tsv", function(r)
    if r.exitCode == 0 then publish(r.stdout) end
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
