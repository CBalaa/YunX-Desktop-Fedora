-- 状态栏小组件：显示 YunX 是否在线（读取 bridge 服务共享状态）。
local function render()
  local line = noctalia.state.get("yunx.latest") or ""
  local online = line ~= ""
  local color = online and "primary" or "on_surface_variant"
  barWidget.render(ui.row({ gap = 6, align = "center" }, {
    ui.glyph({ name = "download", size = 14, color = color }),
    ui.label({ text = online and "YunX ●" or "YunX", color = color }),
  }))
end

noctalia.state.watch("yunx.latest", function(_value)
  render()
end)

function update()
  noctalia.setUpdateInterval(1000)
  render()
end

function onIpc(event, payload)
  if event == "show" then
    noctalia.runAsync("yunxctl show", function(_result)
      noctalia.log("[yunx] widget show triggered")
    end)
    return "ok"
  end
  return "ok"
end
