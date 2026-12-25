-- 进入 Neru Scroll 模式时：
-- 1. 为当前聚焦窗口绘制 Homerow 风格高亮圆角边框 + 顶部居中胶囊铭牌
-- 2. 光标周围的蓝色光环在进入时脉动，随后保持原大小跟随光标
local M = {}

local PAD = 16
local RADIUS = 11

-- 边框位置模式: "center" (一半向内一半向外，默认最严丝合缝) | "outset" (纯向外) | "inset" (纯向内)
local BORDER_MODE = "center"
local BORDER_WIDTH = 6.5
local COLOR_MAIN = { red = 0.318, green = 0.451, blue = 0.961, alpha = 0.96 } -- #5173F5 Linear/Arc 高质感靛宝石蓝

local BADGE_SHADOW = { red = 0.03, green = 0.04, blue = 0.12, alpha = 0.38 }
local BADGE_BG = { red = 0.06, green = 0.08, blue = 0.17, alpha = 0.96 }
local BADGE_BORDER = { red = 0.318, green = 0.451, blue = 0.961, alpha = 0.96 }
local BADGE_ICON = { red = 0.60, green = 0.72, blue = 1.00, alpha = 1.00 }
local BADGE_TEXT = { red = 0.96, green = 0.97, blue = 1.00, alpha = 1.00 }

local HALO_DIAMETER = 40
local HALO_PULSE_DURATION = 2 -- 秒
local HALO_PULSE_COUNT = 3
local HALO_MAX_SCALE = 2.6
local HALO_HALF = math.ceil(HALO_DIAMETER * HALO_MAX_SCALE / 2) + 2
local HALO_SIZE = HALO_HALF * 2

local function pickFont(candidates)
	for _, name in ipairs(candidates) do
		if hs.styledtext.validFont(name) then
			return name
		end
	end
	return ".AppleSystemUIFont"
end

local ICON_FONT = pickFont({ "FiraCode Nerd Font", "FiraCode Nerd Font Mono" })
local MONO_FONT = pickFont({ "JetBrainsMonoNL-Bold", "JetBrainsMono-Regular", "SFMono-Bold", "Menlo-Bold" })

local canvas = nil
local haloCanvas = nil
local haloTap = nil
local haloTimer = nil
local lastX, lastY = nil, nil
local active = false
local winWatcher = nil
local appWatcher = nil

local function buildBadgeText()
	local icon = hs.styledtext.new("󰍽 ", {
		font = { name = ICON_FONT, size = 13 },
		color = BADGE_ICON,
		paragraphStyle = { alignment = "center", lineBreak = "clip" },
	})
	local label = hs.styledtext.new("SCROLL", {
		font = { name = MONO_FONT, size = 11.5 },
		color = BADGE_TEXT,
		kerning = 1.4,
		paragraphStyle = { alignment = "center", lineBreak = "clip" },
	})
	return icon .. label
end

local badgeStyled = buildBadgeText()

local function moveHaloTo(pt)
	if not haloCanvas or not pt then
		return
	end
	if pt.x == lastX and pt.y == lastY then
		return
	end
	lastX, lastY = pt.x, pt.y
	haloCanvas:topLeft({ x = pt.x - HALO_HALF, y = pt.y - HALO_HALF })
end

local function stopHalo()
	if haloTap then
		haloTap:stop()
		haloTap = nil
	end
	if haloTimer then
		haloTimer:stop()
		haloTimer = nil
	end
	if haloCanvas then
		haloCanvas:delete(0.08)
		haloCanvas = nil
	end
	lastX, lastY = nil, nil
end

local function haloFrame(diameter)
	local inset = HALO_HALF - diameter / 2
	return { x = inset, y = inset, w = diameter, h = diameter }
end

local function drawHalo(pressed)
	-- 按下或拖拽时三层一起收紧，保持各层间距。
	local diameter = pressed and 32 or HALO_DIAMETER
	haloCanvas[1] = {
		type = "oval",
		action = "fill",
		frame = haloFrame(diameter),
		fillColor = { red = 0.318, green = 0.451, blue = 0.961, alpha = pressed and 0.24 or 0.15 },
	}
	-- 深色描边让光环在浅色背景上也清晰可见。
	haloCanvas[2] = {
		type = "oval",
		action = "stroke",
		frame = haloFrame(diameter - 8),
		strokeColor = { red = 0.08, green = 0.12, blue = 0.38, alpha = 0.38 },
		strokeWidth = 1.2,
	}
	haloCanvas[3] = {
		type = "oval",
		action = "strokeAndFill",
		frame = haloFrame(diameter - 10),
		fillColor = pressed and { red = 0.34, green = 0.48, blue = 0.98, alpha = 0.48 }
			or { red = 0.318, green = 0.451, blue = 0.961, alpha = 0.28 },
		strokeColor = pressed and { red = 0.74, green = 0.82, blue = 1.00, alpha = 1.00 }
			or { red = 0.44, green = 0.58, blue = 1.00, alpha = 0.96 },
		strokeWidth = pressed and 2.0 or 1.8,
	}
end

local function startHalo(pt)
	stopHalo()
	lastX, lastY = pt.x, pt.y

	haloCanvas = hs.canvas.new({
		x = pt.x - HALO_HALF,
		y = pt.y - HALO_HALF,
		w = HALO_SIZE,
		h = HALO_SIZE,
	})
	haloCanvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces + hs.canvas.windowBehaviors.stationary)
	haloCanvas:level(hs.canvas.windowLevels.popUpMenu)
	haloCanvas:clickActivating(false)

	drawHalo(false)
	haloCanvas:show(0.1)

	local pulseStart = hs.timer.absoluteTime()
	local function stopPulse()
		if pulseStart then
			pulseStart = nil
			haloCanvas:transformation(hs.canvas.matrix.identity())
		end
	end

	local et = hs.eventtap.event.types
	haloTap = hs.eventtap.new({
		et.mouseMoved,
		et.leftMouseDragged,
		et.rightMouseDragged,
		et.otherMouseDragged,
		et.leftMouseDown,
		et.leftMouseUp,
	}, function(e)
		local t = e:getType()
		if t == et.leftMouseDown then
			stopPulse()
			drawHalo(true)
		elseif t == et.leftMouseUp then
			drawHalo(false)
		else
			moveHaloTo(e:location())
		end
		return false
	end)
	haloTap:start()

	haloTimer = hs.timer.doEvery(0.016, function()
		if not active then
			return
		end
		moveHaloTo(hs.mouse.absolutePosition())
		if not pulseStart then
			return
		end

		local progress = (hs.timer.absoluteTime() - pulseStart) / 1e9 / HALO_PULSE_DURATION
		if progress >= 1 then
			stopPulse()
			return
		end
		-- 每次缩放都平滑回到原大小，振幅逐次减小，三层光环始终以光标为中心。
		local pulse = math.sin(math.pi * HALO_PULSE_COUNT * progress) ^ 2
		local scale = 1 + (HALO_MAX_SCALE - 1) * (1 - 0.6 * progress) * pulse
		local offset = HALO_HALF * (1 - scale)
		haloCanvas:transformation(hs.canvas.matrix.translate(offset, offset):scale(scale))
	end)
end

local function stopWinWatcher()
	if winWatcher then
		winWatcher:stop()
		winWatcher = nil
	end
end

local function drawForWindow(win)
	if not win then
		if canvas then
			canvas:hide()
		end
		return
	end

	local f = win:frame()
	if f.w <= 0 or f.h <= 0 then
		return
	end

	local cf = {
		x = f.x - PAD,
		y = f.y - PAD,
		w = f.w + PAD * 2,
		h = f.h + PAD * 2,
	}

	local isNew = (canvas == nil)
	if isNew then
		canvas = hs.canvas.new(cf)
		canvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces + hs.canvas.windowBehaviors.stationary)
		canvas:level(hs.canvas.windowLevels.overlay)
		canvas:clickActivating(false)
	else
		canvas:frame(cf)
	end

	if not isNew then
		while #canvas > 0 do
			canvas:removeElement(#canvas)
		end
	end

	-- 计算边框路径（支持一半向内一半向外 / 纯向外，并对贴屏幕物理边缘的边自动防裁切）
	local half = BORDER_WIDTH / 2
	local offset = 0 -- center: 骑跨窗口边缘（一半向内一半向外）
	local r = RADIUS
	if BORDER_MODE == "outset" then
		offset = -half
		r = RADIUS + half
	elseif BORDER_MODE == "inset" then
		offset = half
		r = math.max(2, RADIUS - half)
	end

	local sf = (win:screen() or hs.screen.mainScreen()):fullFrame()
	local left = math.max(sf.x + half, f.x + offset)
	local top = math.max(sf.y + half, f.y + offset)
	local right = math.min(sf.x + sf.w - half, f.x + f.w - offset)
	local bottom = math.min(sf.y + sf.h - half, f.y + f.h - offset)

	local bxRect = left - cf.x
	local byRect = top - cf.y
	local bwRect = math.max(1, right - left)
	local bhRect = math.max(1, bottom - top)

	canvas[1] = {
		type = "rectangle",
		action = "stroke",
		strokeColor = COLOR_MAIN,
		strokeWidth = BORDER_WIDTH,
		roundedRectRadii = { xRadius = r, yRadius = r },
		frame = { x = bxRect, y = byRect, w = bwRect, h = bhRect },
	}

	-- 顶部居中一体式胶囊铭牌（骑跨在顶边框正中，贴顶时自动下移防切边）
	local ts = canvas:minimumTextSize(badgeStyled)
	local bw = math.ceil(ts.w) + 24
	local bh = 22
	local bx = math.floor(PAD + (f.w - bw) / 2)
	local by = math.max((sf.y - cf.y) + 2, math.floor(byRect - bh / 2))
	local ty = by + math.floor((bh - math.ceil(ts.h)) / 2)

	canvas[2] = {
		type = "rectangle",
		action = "fill",
		fillColor = BADGE_SHADOW,
		roundedRectRadii = { xRadius = (bh + 4) / 2, yRadius = (bh + 4) / 2 },
		frame = { x = bx - 2, y = by - 1, w = bw + 4, h = bh + 4 },
	}
	canvas[3] = {
		type = "rectangle",
		action = "strokeAndFill",
		fillColor = BADGE_BG,
		strokeColor = BADGE_BORDER,
		strokeWidth = 1.5,
		roundedRectRadii = { xRadius = bh / 2, yRadius = bh / 2 },
		frame = { x = bx, y = by, w = bw, h = bh },
	}
	canvas[4] = {
		type = "text",
		text = badgeStyled,
		frame = { x = bx, y = ty, w = bw, h = math.ceil(ts.h) + 2 },
	}

	if isNew then
		canvas:show(0.1)
	else
		canvas:show()
	end
	return f
end

local function watchWindow(win)
	stopWinWatcher()
	if not win then
		return
	end
	local ok, w = pcall(function()
		return win:newWatcher(function(elem, event)
			if not active then
				return
			end
			if event == hs.uielement.watcher.elementDestroyed then
				M.refresh()
			else
				drawForWindow(elem)
			end
		end)
	end)
	if ok and w then
		pcall(function()
			w:start({
				hs.uielement.watcher.windowMoved,
				hs.uielement.watcher.windowResized,
				hs.uielement.watcher.elementDestroyed,
			})
		end)
		winWatcher = w
	end
end

function M.refresh()
	if not active then
		return
	end
	local win = hs.window.focusedWindow()
	local frame = drawForWindow(win)
	watchWindow(win)
	return frame
end

function M.show()
	active = true
	local frame = M.refresh()
	local pt = hs.mouse.absolutePosition()
	-- 仅在进入 Scroll 时将窗口外的光标移回中心，刷新边框时不移动。
	if frame and (pt.x < frame.x or pt.x >= frame.x2 or pt.y < frame.y or pt.y >= frame.y2) then
		pt = hs.mouse.absolutePosition(frame.center)
	end
	startHalo(pt)
	if not appWatcher then
		appWatcher = hs.application.watcher.new(function(_, event)
			if active and event == hs.application.watcher.activated then
				hs.timer.doAfter(0.03, M.refresh)
			end
		end)
		appWatcher:start()
	end
end

function M.hide()
	active = false
	stopHalo()
	stopWinWatcher()
	if appWatcher then
		appWatcher:stop()
		appWatcher = nil
	end
	if canvas then
		canvas:delete(0.1)
		canvas = nil
	end
end

return M
