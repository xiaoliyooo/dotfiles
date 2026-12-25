local M = {}
local log = hs.logger.new("im_switcher")
local imIndicator = require("modules.im_indicator")

local ABC = "com.apple.keylayout.ABC"
local PINYIN = "com.tencent.inputmethod.wetype.pinyin"
local KOREAN_PREFIX = "com.apple.inputmethod.Korean"
local KITTY_BUNDLE_ID = "net.kovidgoyal.kitty"
local FLOATING_INPUT_BUNDLE_IDS = { "com.runningwithcrayons.Alfred", "com.apple.Spotlight" }
local KITTY_CONTEXT_SCRIPT = hs.configdir .. "/scripts/kitty_im_context.py"

local IM_NAMES = {
	[ABC] = "ABC",
	[PINYIN] = "拼音",
}

local function imName(id)
	return IM_NAMES[id] or "한국어"
end

local function resolveCommand(name)
	local out, ok = hs.execute("command -v " .. name, true)
	return ok and out:match("([^\r\n]+)%s*$") or nil
end

local macismPath = assert(resolveCommand("macism"), "macism not found in PATH")
local python3Path = resolveCommand("python3")

local appToIM = {
	-- ABC
	["com.microsoft.VSCode"] = ABC, -- Visual Studio Code
	["com.google.antigravity"] = ABC, -- Antigravity
	["com.googlecode.iterm2"] = ABC, -- iTerm
	["net.kovidgoyal.kitty"] = ABC, -- kitty（聚焦在 Agent 对话框时自动切微信输入法）
	["com.apple.finder"] = ABC, -- 访达
	["com.jinghaoshe.qspace.pro"] = ABC, -- QSpace Pro
	-- 微信输入法
	["com.tencent.xinWeChat"] = PINYIN, -- 微信
	["com.electron.lark"] = PINYIN, -- 飞书
	["com.bot.pc.doubao"] = PINYIN, -- 豆包
	["md.obsidian"] = PINYIN, -- Obsidian
	["com.alibaba.tongyi"] = PINYIN, -- 千问
}

local function floatingInputOpen()
	for _, bundleID in ipairs(FLOATING_INPUT_BUNDLE_IDS) do
		for _, app in ipairs(hs.application.applicationsForBundleID(bundleID)) do
			if app:focusedWindow() then
				return true
			end
		end
	end
	return false
end

local function isFrontmost(bundleID)
	local app = hs.application.frontmostApplication()
	return app and app:bundleID() == bundleID
end

local activeTask
local activeDetectTask
local switchRequest = 0

local function cancelSwitch()
	switchRequest = switchRequest + 1

	if activeDetectTask then
		activeDetectTask:terminate()
		activeDetectTask = nil
	end

	if activeTask then
		activeTask:terminate()
		activeTask = nil
	end
end

local function runMacism(target, bundleID, request)
	if request ~= switchRequest or (bundleID and not isFrontmost(bundleID)) then
		return
	end

	-- macism 4 优先在当前应用内切换，传 0 禁止回退到临时窗口。
	local task
	task = hs.task.new(macismPath, function(exitCode, _, stderr)
		if activeTask == task then
			activeTask = nil
		end

		if request ~= switchRequest then
			return
		end

		if exitCode ~= 0 then
			local detail = stderr and stderr:gsub("%s+$", "") or "unknown error"
			log.e("macism failed (%s): %s", tostring(exitCode), detail)
		end
	end, { target, "0" })

	if not task then
		log.e("failed to create macism task")
		return
	end

	activeTask = task
	if not task:start() then
		if request == switchRequest then
			activeTask = nil
		end
		log.e("failed to start macism")
	end
end

local function switchTo(target, bundleID)
	if not target then
		return
	end

	cancelSwitch()
	runMacism(target, bundleID, switchRequest)
end

local function switchWithIndicator(target, app)
	local bundleID = app and app:bundleID()
	-- Alfred 或 Spotlight 接管键盘时，跳过后台 kitty 的光标提示。
	if bundleID == KITTY_BUNDLE_ID and not floatingInputOpen() then
		local anchor = imIndicator.captureAnchor(app)
		if anchor then
			imIndicator.show(anchor, imName(target))
		end
	end
	switchTo(target, bundleID)
end

-- kitty 内根据当前聚焦的终端上下文动态选择输入法：
-- 聚焦在 Agent CLI（agy/opencode/claude/codex）时切微信输入法，否则切 ABC。
local function switchForKitty(app)
	local fallback = appToIM[KITTY_BUNDLE_ID]
	local pid = app:pid()
	if not (python3Path and pid and hs.fs.attributes(KITTY_CONTEXT_SCRIPT)) then
		switchTo(fallback, KITTY_BUNDLE_ID)
		return
	end

	cancelSwitch()
	local request = switchRequest
	local kittenPath = (app:path() or "/Applications/kitty.app") .. "/Contents/MacOS/kitten"

	local task
	task = hs.task.new(python3Path, function(exitCode, stdout)
		if activeDetectTask == task then
			activeDetectTask = nil
		end
		if request ~= switchRequest or not isFrontmost(KITTY_BUNDLE_ID) then
			return
		end
		local result = (stdout or ""):match("^%s*(.-)%s*$")
		local target = (exitCode == 0 and result:sub(1, 6) == "agent:") and PINYIN or fallback
		if hs.keycodes.currentSourceID() ~= target then
			runMacism(target, KITTY_BUNDLE_ID, request)
		end
	end, { KITTY_CONTEXT_SCRIPT, tostring(pid), kittenPath })

	activeDetectTask = task
	if not (task and task:start()) then
		activeDetectTask = nil
		switchTo(fallback, KITTY_BUNDLE_ID)
	end
end

-- tmux 在 kitty 内切换到 musicfox 时不会触发应用激活事件，复用 kitty 上下文检测。
function M.musicfoxFocused()
	local app = hs.application.frontmostApplication()
	if not app or app:bundleID() ~= KITTY_BUNDLE_ID or floatingInputOpen() then
		return
	end
	switchForKitty(app)
end

local function switchIfNeeded(app)
	if not app then
		return
	end
	local bundleID = app:bundleID()
	if bundleID == KITTY_BUNDLE_ID then
		switchForKitty(app)
		return
	end

	local target = bundleID and appToIM[bundleID]
	if target then
		switchTo(target, bundleID)
	else
		cancelSwitch()
	end
end

local watcher

local function cycleSources()
	local sources = hs.fnutils.concat(hs.keycodes.layouts(true), hs.keycodes.methods(true))
	for _, id in ipairs(sources) do
		if id:sub(1, #KOREAN_PREFIX) == KOREAN_PREFIX then
			return id
		end
	end
end

function M.toggle()
	local current = hs.keycodes.currentSourceID()
	local target = current == PINYIN and ABC or PINYIN
	switchWithIndicator(target, hs.application.frontmostApplication())
end

function M.toKorean()
	local korean = cycleSources()
	if korean then
		switchWithIndicator(korean, hs.application.frontmostApplication())
	end
end

function M.bindHotkeys()
	hs.hotkey.bind({ "ctrl" }, "Q", M.toggle)
	hs.hotkey.bind({ "ctrl", "shift" }, "Q", M.toKorean)
end

function M.start()
	watcher = hs.application.watcher.new(function(_, eventType, app)
		if eventType == hs.application.watcher.activated then
			switchIfNeeded(app)
		end
	end)
	watcher:start()
	switchIfNeeded(hs.application.frontmostApplication())
end

return M
