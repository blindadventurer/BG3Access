local M = {}
M.steps = {
["TST_Quest"]={{"Talked","h1","TST_Quest_Talk"},{"ReadNote","h2","TST_Quest_Read"},{"OpenedChest","h3","TST_Quest_Open"},{"MetSage","h4","TST_Quest_Talk"}},
["TST_Quest_SUB_Side"]={{"SubStep","h5","TST_Quest_SUB_Side_Do"}},
}
M.oh = {}
return M
