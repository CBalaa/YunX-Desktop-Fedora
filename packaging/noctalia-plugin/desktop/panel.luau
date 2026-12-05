-- 下载/状态面板：显示 bridge 服务发布的状态，并提供"打开 YunX"按钮。
-- API 依据 Noctalia 官方 example（panel.render + ui.column(props, children) + onClick 字符串）。
local function render()
  local line = noctalia.state.get("yunx.latest") or "（未连接）"
  panel.render(ui.column({ gap = 12 }, {
    ui.label({ text = "YunX 下载状态", fontSize = 16, fontWeight = "bold" }),
    ui.label({ text = line }),
    ui.row({ gap = 8 }, {
      ui.button({ text = "打开 YunX", onClick = "onShowClicked" }),
      ui.button({ text = "关闭", glyph = "close", onClick = "onCloseClicked" }),
    }),
  }))
end

function onOpen(_context)
  render()
end

noctalia.state.watch("yunx.latest", function(_value)
  render()
end)

function onShowClicked()
  noctalia.runAsync("yunxctl show", function(r)
    noctalia.log("[yunx] show exit=" .. tostring(r.exitCode))
  end)
  panel.close()
end

function onCloseClicked()
  panel.close()
end
