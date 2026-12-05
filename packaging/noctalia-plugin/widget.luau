-- 状态栏小组件（草案）：显示 YunX 是否运行。
function update()
  local line = noctalia.state["yunx.latest"] or ""
  noctalia.setUpdateInterval(1000)
  if line == "" then
    widget.render(ui.label({ text = "YunX ·" }))
  else
    widget.render(ui.label({ text = "YunX ●" }))
  end
end

function onIpc(event, payload)
  return "ok"
end
