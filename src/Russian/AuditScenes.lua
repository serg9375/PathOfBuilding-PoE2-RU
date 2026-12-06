-- Path of Building: русская локализация
--
-- Module: Russian AuditScenes
-- Dev-only: перечень экранов/окон для Audit.lua. Каждая сцена - функция подготовки состояния;
-- проверки, скриншоты и обход контролов делает Audit.lua.
local M = { }

local function click(c)
	if c and c.onClick then c.onClick() end
end

local function setCheck(c, state)
	c.state = state
	if c.changeFunc then c.changeFunc(state) end
end

local function sortedKeys(t)
	local keys = { }
	for k in pairs(t) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
	return keys
end

function M.run(ctx)
	local scene, wait, main, russian = ctx.scene, ctx.wait, ctx.main, ctx.russian
	local grab, fail, out = ctx.grab, ctx.fail, ctx.out
	local full = { dropdowns = true, tooltips = true }
	local sel = os.getenv("POB_RU_PHASE")
	local function phase(name) return not sel or sel:find(name, 1, true) end

	-- Тестовые данные сцен (поисковые запросы, пути, имена файлов и предмета) не считаются английскими остатками
	ctx.allowUser("class:ranger life zzzzqq fire support C:/does/not/exist a.xml' 'b.xml' test.xml x.xml")

	-- ------------------------------------------------------------ список сборок
	main:SetMode("LIST")
	wait(30)
	local listMode = main.modes.LIST
	local lc = listMode.controls.buildList
	-- список сборок: собственные слова пользователя (названия сборок и папок) не считаются английскими остатками
	for _, b in ipairs(lc.list) do
		ctx.allowUser(b.buildName)
		ctx.allowUser(b.folderName)
	end
	ctx.allowUser(ctx.name)
	if phase("list") then
		scene("list/main", function() end, { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		local firstBuild, firstFolder
		for i, b in ipairs(lc.list) do
			if b.folderName and not firstFolder then firstFolder = i end
			if b.buildName and not firstBuild then firstBuild = i end
		end
		if firstBuild then
			scene("list/select-build", function() lc.selIndex = firstBuild lc.selValue = lc.list[firstBuild] end, { tooltips = true })
			scene("list/popup-rename", function() lc:RenameBuild(lc.list[firstBuild]) end, { tooltips = true })
			scene("list/popup-copy", function() lc:RenameBuild(lc.list[firstBuild], true) end)
			scene("list/popup-delete-build", function() lc:DeleteBuild(lc.list[firstBuild]) end)
		end
		if firstFolder then
			scene("list/popup-rename-folder", function() lc:RenameBuild(lc.list[firstFolder]) end)
			scene("list/popup-delete-folder", function() lc:DeleteBuild(lc.list[firstFolder]) end)
		end
		scene("list/popup-newfolder", function() lc:NewFolder() end)
		scene("list/search", function() listMode.controls.searchText:SetText("class:ranger") end)
		scene("list/search-clear", function() listMode.controls.searchText:SetText("") end, { noShot = true })
		scene("list/popup-options", function() main:OpenOptionsPopup() end, { tooltips = true })
		scene("list/popup-about", function() main:OpenAboutPopup() end, { noEnglish = true })
		scene("list/popup-path", function() main:OpenPathPopup("C:/does/not/exist", "Access denied", true) end)
	end

	-- ------------------------------------------------------------ окна приложения
	scene("main/options", function() main:OpenOptionsPopup() end, { tooltips = true, shotTips = 2 })
	scene("main/about-changelog", function() main:OpenAboutPopup() end, { noEnglish = true })
	scene("main/about-help-1", function() main:OpenAboutPopup(1) end, { noPlaceholder = true })
	scene("main/popup-update", function() launch.updateAvailable = "none" main:OpenUpdatePopup() end, { noEnglish = false })
	scene("main/toast-update", function()
		main.toastMessages[#main.toastMessages + 1] = "Update Available\nAn update has been downloaded and is ready\nto be applied."
	end, { wait = 40, keepPopup = true, after = function()
		main.toastMode = "HIDING" main.toastStart = GetTime() - 1000
		wait(10)
	end })
	scene("main/toast-noupdate", function()
		main.toastMessages[#main.toastMessages + 1] = "No update available\nYou are running the latest version."
	end, { wait = 40, after = function()
		main.toastMode = "HIDING" main.toastStart = GetTime() - 1000
		wait(10)
	end })
	scene("main/toast-failed", function()
		main.toastMessages[#main.toastMessages + 1] = "Update check failed!\nCould not connect to the server."
	end, { wait = 40, after = function()
		main.toastMode = "HIDING" main.toastStart = GetTime() - 1000
		wait(10)
	end })
	-- подтверждения и сообщения с реальными текстами из исходников
	scene("popup/msg-error", function() main:OpenMessagePopup("Error", "Couldn't rename 'a.xml' to 'b.xml': File exists") end)
	scene("popup/msg-import-error", function() main:OpenMessagePopup("Import Error", "Build file is empty or unreadable.") end)
	scene("popup/msg-folder-not-empty", function() main:OpenMessagePopup("Delete Folder", "The folder is not empty.") end)
	scene("popup/msg-socket-group", function() main:OpenMessagePopup("Delete Socket Group", "This socket group cannot be deleted as it is created by an equipped item.") end)
	scene("popup/msg-success", function() main:OpenMessagePopup("Success", "Build file exported successfully to:\nC:/x/y.build") end)
	scene("popup/msg-tree-unknown", function() main:OpenMessagePopup("Unknown Passive Tree Version", "The build you are trying to load uses an unrecognised version of the passive skill tree.\nYou may need to update the program before loading this build.") end)
	scene("popup/msg-tree-converted", function() main:OpenMessagePopup("Tree Converted", "The tree has been converted to 0.5.\nNote that some or all of the passives may have been de-allocated due to changes in the tree.\n\nYou can switch back to the old tree using the tree selector at the bottom left.") end)
	scene("popup/msg-poeurl", function() main:OpenMessagePopup("PoEURL Shortener", "Failed to get PoEURL link. Try again later.") end)
	scene("popup/msg-save-failed", function() main:OpenMessagePopup("Error", "Couldn't save the build file:\nx.xml\nMake sure the save folder exists and is writable.") end)
	scene("popup/msg-folder-into-itself", function() main:OpenMessagePopup("Error", "A folder cannot be copied into itself.") end)
	scene("popup/confirm-delete-all-items", function() main:OpenConfirmPopup("Delete All", "Are you sure you want to delete all items in this build?", "Delete", function() end) end)
	scene("popup/confirm-delete-item", function() main:OpenConfirmPopup("Delete Item", "Heavy Belt is currently equipped in Body Armour.\nAre you sure you want to delete it?", "Delete", function() end) end)
	scene("popup/confirm-delete-groups", function() main:OpenConfirmPopup("Delete All", "Are you sure you want to delete all socket groups in this build?", "Delete", function() end) end)
	scene("popup/confirm-delete-tree", function() main:OpenConfirmPopup("Delete Tree", "Are you sure you want to delete 'Default'?", "Delete", function() end) end)
	scene("popup/confirm-class-change", function() main:OpenConfirmPopup("Class Change", "Changing class to Witch will reset your passive tree.\nThis can be avoided by connecting ascendancy nodes.", "Continue", function() end) end)
	scene("popup/confirm-char-import", function() main:OpenConfirmPopup("Character Import", "Importing the passive tree will overwrite your current tree.", "Import", function() end) end)
	scene("popup/confirm-build-import", function() main:OpenConfirmPopup("Build Import", "^xFF7700Warning:^7 Importing to the current build will erase ALL existing data for this build.", "Import", function() end) end)
	scene("popup/confirm-overwrite", function() main:OpenConfirmPopup("Overwrite?", "A file already exists at:\nC:/x/y.build\n\nOverwrite it?", "Overwrite", function() end) end)
	scene("popup/confirm-folder-delete", function() main:OpenConfirmPopup("Confirm Folder Delete", "The folder is not empty.\nAre you sure you want to delete folder:\nAmazon\nThis cannot be undone.", "Delete", function() end) end)
	scene("popup/confirm-delete-loadout", function() main:OpenConfirmPopup("Delete Loadout", "Are you sure you want to delete 'Default'?", "Delete", function() end) end)
	scene("popup/confirm-extra", function() main:OpenConfirmPopup("Save Changes", "Save changes?", "Save", function() end, "Discard", function() end) end)
	scene("popup/newfolder", function() main:OpenNewFolderPopup("", function() end) end)
	scene("popup/noteedit", function() main:OpenNoteEditPopup("Edit Note", "заметка", function() end, "generated") end)
	scene("popup/cloud-error", function() main:OpenCloudErrorPopup("test.xml") end)

	-- ------------------------------------------------------------ сборка
	main:SetMode("BUILD", ctx.path or false, ctx.name)
	wait(5)
	while not (main.mode == "BUILD" and not main.newMode) do coroutine.yield() end
	wait(80)
	local build = main.modes.BUILD
	local function view(mode)
		return function() build.viewMode = mode end
	end
	local tabs = { TREE = build.treeTab, SKILLS = build.skillsTab, ITEMS = build.itemsTab, CALCS = build.calcsTab,
		CONFIG = build.configTab, NOTES = build.notesTab, PARTY = build.partyTab, IMPORT = build.importTab, COMPARE = build.compareTab }

	-- верхняя панель и боковая панель
	if phase("top") then
		scene("build/topbar", view("TREE"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		scene("build/popup-save", function() build:OpenSavePopup("LIST") end)
		scene("build/popup-save-exit", function() build:OpenSavePopup("EXIT") end)
		scene("build/popup-saveas", function() build:OpenSaveAsPopup() end, { tooltips = true })
		scene("build/popup-conversion", function() build:OpenConversionPopup() end)
		scene("build/popup-loadouts", function() build:OpenBuildSetManagePopup() end, { tooltips = true })
		scene("build/popup-spectre", function() build:OpenSpectreLibrary("Spectre") end, { wait = 20 })
		scene("build/popup-beast", function() build:OpenSpectreLibrary("Beast") end, { wait = 20 })
		scene("build/warnings-hover", function()
			local w = build.controls.warnings
			if #w.lines == 0 then w.lines[1] = "Test warning line 1" end
			local x, y = w:GetPos()
			ctx.setCursor(x + 8, y + 8)
		end, { wait = 10 })
		ctx.setCursor(-100, -100)
		-- каждая группа гнёзд как основная: открывает разные элементы боковой панели
		local groups = build.skillsTab and build.skillsTab.socketGroupList or { }
		for i = 1, math.min(#groups, 6) do
			scene("build/sidebar-group" .. i, function() build.mainSocketGroup = i build.buildFlag = true build.viewMode = "TREE" end,
				{ wait = 30, dropdowns = true, tooltips = true })
		end
	end

	-- дерево
	if phase("tree") then
		local tt = tabs.TREE
		local viewer = tt.viewer
		local treeView
		local viewerDraw = viewer.Draw
		function viewer:Draw(b, viewPort, ...)
			treeView = viewPort
			return viewerDraw(self, b, viewPort, ...)
		end
		scene("tree/default", view("TREE"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		scene("tree/search", function() tt.controls.treeSearch:SetText("life") end, { wait = 15 })
		scene("tree/search-clear", function() tt.controls.treeSearch:SetText("") end, { noShot = true })
		scene("tree/heatmap", function() setCheck(tt.controls.treeHeatMap, true) end, { dropdowns = true, tooltips = true, shotDropdowns = true })
		scene("tree/powerreport", function() click(tt.controls.powerReport) end, { wait = 40, tooltips = true })
		setCheck(tt.controls.treeHeatMap, false)
		scene("tree/compare", function() setCheck(tt.controls.compareCheck, true) end, { dropdowns = true, shotDropdowns = true })
		setCheck(tt.controls.compareCheck, false)
		scene("tree/popup-reset", function() click(tt.controls.reset) end)
		scene("tree/popup-specmanage", function() tt:OpenSpecManagePopup() end, { tooltips = true })
		scene("tree/popup-import", function() tt:OpenImportPopup() end, { tooltips = true })
		scene("tree/popup-export", function() tt:OpenExportPopup() end, { tooltips = true })
		for _, ver in ipairs(sortedKeys(treeVersions)) do
			scene("tree/popup-convert-" .. ver, function() tt:OpenVersionConvertPopup(ver, true) end, { noShot = ver ~= sortedKeys(treeVersions)[1] })
		end
		scene("tree/popup-convert-all", function() tt:OpenVersionConvertAllPopup(sortedKeys(treeVersions)[1]) end)
		-- узлы дерева: наведение курсора
		local function nodeAt(kind)
			local tree = build.spec.tree
			local scale = math.min(treeView.width, treeView.height) / tree.size * viewer.zoom
			local ox = viewer.zoomX + treeView.x + treeView.width / 2
			local oy = viewer.zoomY + treeView.y + treeView.height / 2
			local best, bestD
			for _, node in pairs(build.spec.nodes) do
				if node.type == kind and node.rsq and node.group and not node.isProxy and not node.group.isProxy and node.dn then
					local sx, sy = node.x * scale + ox, node.y * scale + oy
					if sx > treeView.x + 100 and sx < treeView.x + treeView.width - 400 and sy > treeView.y + 200 and sy < treeView.y + treeView.height - 400 then
						local d = (sx - ox) ^ 2 + (sy - oy) ^ 2
						if not bestD or d < bestD then best, bestD = { sx, sy }, d end
					end
				end
			end
			return best
		end
		for _, kind in ipairs({ "Normal", "Notable", "Keystone", "Socket", "AscendClassStart" }) do
			scene("tree/node-" .. kind, function()
				build.viewMode = "TREE"
				wait(10)
				local pos = treeView and nodeAt(kind)
				if not pos then error("нет узла " .. kind) end
				ctx.setCursor(pos[1], pos[2])
			end, { wait = 12, noShot = false })
			ctx.setCursor(-100, -100)
		end
	end

	-- умения
	if phase("skills") then
		local st = tabs.SKILLS
		scene("skills/default", view("SKILLS"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 4 })
		scene("skills/popup-setmanage", function() st:OpenSkillSetManagePopup() end, { tooltips = true })
		local gems = st.gemSlots
		local function gemSlotDrop(i, text, hover)
			return function()
				build.viewMode = "SKILLS"
				local slot = gems[i]
				st:SelectControl(slot.nameSpec)
				if text then
					slot.nameSpec:SetText(text)
					slot.nameSpec.buf = text
					slot.nameSpec:BuildList(text)
				end
				wait(5)
				if hover then
					local x, y = slot.nameSpec:GetPos()
					local _, h = slot.nameSpec:GetSize()
					ctx.setCursor(x + 40, y + h + (hover - 0.5) * (h - 4))
				end
			end
		end
		if gems and gems[1] then
			scene("skills/gemlist", gemSlotDrop(1), { wait = 12 })
			scene("skills/gemlist-hover1", gemSlotDrop(1, nil, 2), { wait = 15 })
			scene("skills/gemlist-hover2", gemSlotDrop(1, nil, 5), { wait = 15 })
			scene("skills/gemlist-search-fire", gemSlotDrop(1, "fire", 1), { wait = 15 })
			scene("skills/gemlist-search-support", gemSlotDrop(1, "support", 1), { wait = 15 })
			scene("skills/gemlist-search-ru", gemSlotDrop(1, "огн", 1), { wait = 15 })
			scene("skills/gemlist-nomatch", gemSlotDrop(1, "zzzzqq"), { wait = 12 })
			st:SelectControl()
			ctx.setCursor(-100, -100)
			-- поддержки: вторая и далее ячейки
			if gems[2] then scene("skills/gemlist-slot2", gemSlotDrop(2, nil, 1), { wait = 15 }) st:SelectControl() ctx.setCursor(-100, -100) end
			-- подсказка по камню в ячейке
			scene("skills/gem-hover", function()
				build.viewMode = "SKILLS"
				local x, y = gems[1].nameSpec:GetPos()
				ctx.setCursor(x + 20, y + 8)
			end, { wait = 12 })
			ctx.setCursor(-100, -100)
		end
		-- разные группы
		local groups = st.socketGroupList or { }
		for i = 1, math.min(#groups, 8) do
			scene("skills/group" .. i, function()
				build.viewMode = "SKILLS"
				st.controls.groupList.selIndex = i
				st.controls.groupList.selValue = groups[i]
				st:SetDisplayGroup(groups[i])
			end, { wait = 15, dropdowns = true, tooltips = true, shotDropdowns = i <= 2 })
		end
	end

	-- предметы
	if phase("items") then
		local it = tabs.ITEMS
		scene("items/default", view("ITEMS"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 4 })
		-- слоты со снаряжением: выпадающие списки слотов и подсказки
		scene("items/slot-dropdowns", function()
			build.viewMode = "ITEMS"
		end, { dropdowns = true, shotDropdowns = true })
		-- подсказка предмета в списке и сравнение
		scene("items/list-hover", function()
			local l = it.controls.itemList
			local x, y = l:GetPos()
			ctx.setCursor(x + 40, y + 10)
		end, { wait = 15 })
		ctx.setCursor(-100, -100)
		-- выбираем разные предметы в display
		local ids = { }
		for _, id in ipairs(it.orderedItems or { }) do ids[#ids + 1] = id end
		if #ids == 0 then for id in pairs(it.items or { }) do ids[#ids + 1] = id end end
		table.sort(ids)
		local shownBases = { }
		local n = 0
		for _, id in ipairs(ids) do
			local item = it.items[id]
			if item and item.base and not shownBases[item.base.type or "?"] then
				shownBases[item.base.type or "?"] = true
				n = n + 1
				if n <= 12 then
					scene("items/display-" .. n .. "-" .. tostring(item.base.type):gsub("%W", "_"), function()
						build.viewMode = "ITEMS"
						it:SetDisplayItem(item)
					end, { wait = 15, dropdowns = true, tooltips = true, shotDropdowns = n <= 3 })
				end
			end
		end
		scene("items/popup-edit-text", function() it:EditDisplayItemText() end, { tooltips = true })
		scene("items/popup-anoint", function() it:AnointDisplayItem(1) end)
		scene("items/popup-corrupt", function() it:CorruptDisplayItem() end)
		scene("items/popup-addmod", function() it:AddCustomModifierToDisplayItem() end, { tooltips = true, dropdowns = true, shotDropdowns = true })
		scene("items/popup-itemsets", function() it:OpenItemSetManagePopup() end, { tooltips = true })
		scene("items/unique-db", function() click(it.controls.uniqueButton) end, { wait = 30, dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 2 })
		scene("items/rare-db", function() click(it.controls.rareButton) end, { wait = 30, dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 2 })
		scene("items/db-search-ru", function()
			local db = it.controls.uniqueDB
			click(it.controls.uniqueButton)
			if db.controls.search then db.controls.search:SetText("огн") end
		end, { wait = 20 })
		click(it.controls.uniqueButton)
		-- окно создания предмета: по каждой категории баз
		local typeCount = 0
		local d = build.data
		scene("items/popup-craft", function() it:CraftItem() end, { dropdowns = true, tooltips = true, shotDropdowns = true })
		if d.itemBaseTypeList then
			for ti, typeName in ipairs(d.itemBaseTypeList) do
				typeCount = typeCount + 1
				scene("items/craft-type-" .. ti .. "-" .. typeName:gsub("%W", "_"), function()
					it:CraftItem()
					local p = main.popups[1]
					local type_ = p.controls.type
					type_.selIndex = ti
					type_.selFunc(ti, typeName)
				end, { wait = 8, dropdowns = ti <= 6 or ti % 5 == 0, shotDropdowns = ti <= 3, noShot = ti > 4 })
			end
		end
	end

	-- статические проверки ширины подписей (все строки, независимо от того, показаны ли они у этой сборки)
	local function measure(height, font, text)
		return DrawStringWidth(height, font, russian.Translate(text))
	end
	-- Подпись помещается, если влезает по ширине либо в исходном размере, либо в минимально допустимом (12 px)
	local function fits(height, font, text, allowed)
		local w = measure(height, font, text)
		if w <= allowed then return true, w end
		local w12 = measure(12, font, text)
		return w12 <= allowed, w12
	end
	local function staticCalcs()
		local ct = tabs.CALCS
		local n = 0
		for _, section in ipairs(ct.sectionList) do
			for _, sub in ipairs(section.subSection) do
				local head = sub.label
				local allowed = section.width - 52
				n = n + 1
				local w = measure(16, "VAR BOLD", head .. ":")
				if w > allowed then
					fail("calcs/static-labels", "CALCS_HEADER", section.id or "", head, russian.Translate(head), string.format("width=%d allowed=%d", w, allowed))
				end
				for _, row in ipairs(sub.data) do
					if row.label then
						n = n + 1
						local ok, w2 = fits(16, "VAR", row.label .. "^7:", 128)
						if not ok then
							fail("calcs/static-labels", "CALCS_LABEL", section.id or "", row.label, russian.Translate(row.label), string.format("width12=%d allowed=128", w2))
						end
					end
				end
			end
		end
		out("audit.log", "calcs static: " .. n)
	end
	local function staticConfig()
		local cf = tabs.CONFIG
		local labelOf = { }
		for _, c in pairs(cf.controls) do
			if type(c) == "table" and c._className == "LabelControl" and c.anchor and c.anchor.point == "RIGHT" and c.anchor.other then
				labelOf[c.anchor.other] = c
			end
		end
		local n = 0
		for var, C in pairs(cf.varControls) do
			local text, height, gap
			if C.labelWidth and C.label then
				text, height, gap = C:GetProperty("label"), 14, 5
			elseif labelOf[C] then
				local L = labelOf[C]
				text, height, gap = L:GetProperty("label"), tonumber(L:GetProperty("height")) or 14, 4
			end
			if type(text) == "string" and text ~= "" then
				n = n + 1
				local allowed = 234 - gap - 8
				local ok, w = fits(height, "VAR", text, allowed)
				if not ok then
					fail("config/static-labels", "CONFIG_LABEL", var, text, russian.Translate(text), string.format("height=%d width12=%d allowed=%d", height, w, allowed))
				end
			end
		end
		out("audit.log", "config static: " .. n)
	end
	if phase("static") then
		scene("calcs/static-labels", view("CALCS"), { noShot = true, after = staticCalcs })
		scene("config/static-labels", view("CONFIG"), { noShot = true, after = staticConfig })
	end

	-- расчёты
	if phase("calcs") then
		local ct = tabs.CALCS
		scene("calcs/default", view("CALCS"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		scene("calcs/hover", function()
			ctx.setCursor(600, 300)
		end, { wait = 12 })
		ctx.setCursor(-100, -100)
	end

	-- конфигурация
	if phase("config") then
		local cf = tabs.CONFIG
		scene("config/default", view("CONFIG"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		scene("config/all", function() build.viewMode = "CONFIG" cf.toggleConfigs = true end, { wait = 20, dropdowns = true, tooltips = true })
		scene("config/search-life", function() cf.controls.search:SetText("life") end, { wait = 20 })
		scene("config/search-clear", function() cf.controls.search:SetText("") end, { noShot = true })
		scene("config/popup-sets", function() cf:OpenConfigSetManagePopup() end, { tooltips = true })
		cf.toggleConfigs = false
	end

	-- заметки, группа, импорт, сравнение
	if phase("misc") then
		scene("notes/default", view("NOTES"), { tooltips = true, shotTips = 2 })
		scene("notes/colorcodes", function() click(tabs.NOTES.controls.toggleColorCodes) end)
		scene("party/default", view("PARTY"), { dropdowns = true, tooltips = true, shotTips = 2 })
		scene("party/advanced", function() setCheck(tabs.PARTY.controls.ShowAdvanceTools, true) end, { dropdowns = true, tooltips = true })
		scene("import/default", view("IMPORT"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 3 })
		local im = tabs.IMPORT
		for _, mode in ipairs({ "GETACCOUNTNAME", "SELECTCHAR", "IMPORTING", "GETSESSIONID", "DOWNLOADCHARLIST" }) do
			scene("import/mode-" .. mode, function() build.viewMode = "IMPORT" im.charImportMode = mode end, { wait = 12, dropdowns = true, tooltips = true })
		end
		im.charImportMode = "AUTHENTICATION"
		scene("compare/default", view("COMPARE"), { dropdowns = true, tooltips = true, shotDropdowns = true, shotTips = 2 })
		scene("compare/popup-import", function() tabs.COMPARE:OpenImportPopup() end, { tooltips = true })
		scene("compare/popup-importfolder", function() tabs.COMPARE:OpenImportFolderPopup() end, { wait = 20, tooltips = true })
	end
end

return M
