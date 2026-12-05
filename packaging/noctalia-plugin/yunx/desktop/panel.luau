-- 下载/状态面板（草案）：显示状态并提供"打开 YunX"按钮。
function onOpen(context)
  local line = noctalia.state["yunx.latest"] or ""
  panel.render(ui.column({
    ui.label({ text = "YunX 状态" }),
    ui.label({ text = (line == "" and "未连接" or line) }),
    ui.button({
      label = "打开 YunX",
      onPress = function()
        noctalia.runAsync("yunxctl show", function(r)
          noctalia.log("[yunx] show exit=" .. tostring(r.exitCode))
        end)
        panel.close()
      end,
    }),
  }))
end
