--[[
	AetherUI v4.2.0 - Aether Hub (estilo vermelho / painel escuro)

	Layout: painel central (barra de titulo vermelha, X, busca embaixo, canto de redimensionar) com as abas FORA do painel,
	alternando de lado: aba 1 esquerda, aba 2 direita, aba 3 esquerda (abaixo da 1), e assim por diante.
	Visual: vermelho + painel escuro semitransparente. Aba Configuracoes embutida (sempre a ultima).
	O X minimiza para um botao HUD arrastavel (toque/clique abre/fecha).
	Autosave: toggles, sliders, dropdowns, radios e cores sao salvos sozinhos e
	restaurados ao reabrir (precisa de writefile/readfile do executor).

	API (mesma da versao anterior, estilo Rayfield + Add*):
	  AetherUI.CreateWindow({ Name, Title, Size, Accent, ToggleKey,
	                          ConfigurationSaving = { Enabled, FolderName, FileName }, OnClose })
	  Window:AddTab / CreateTab(name, icon)   -- icon opcional: "rbxassetid://..." ou numero
	  Tab:AddSection / AddLabel / AddButton / AddToggle / AddSlider / AddDropdown /
	      AddMultiDropdown / AddRadioGroup / AddColorPicker   (e Create* equivalentes)
	  Window:Minimize / Restore / Close / Destroy / SelectTab / SetTitle / Notify
	  Window:ExportConfig / ImportConfig / SaveConfig / LoadConfig / DeleteConfig / ListConfigs
	  AetherUI.Notify, AetherUI.SetAccent, AetherUI.Flags
]]

-- Referencias clonadas: comparar o servico guardado aqui com o do jogo nao bate.
local function getService(name)
	local service = game:GetService(name)
	if typeof(cloneref) == "function" then
		local ok, clone = pcall(cloneref, service)
		if ok and clone then return clone end
	end
	return service
end

local TweenService = getService("TweenService")
local UserInputService = getService("UserInputService")
local Players = getService("Players")
local HttpService = getService("HttpService")

-- O jogo consegue ler o console (LogService): no executor os avisos ficam mudos.
-- Para depurar: getgenv().AETHER_DEBUG = true antes de carregar.
local warn = warn
if typeof(getgenv) == "function" then
	local ok, debugOn = pcall(function() return getgenv().AETHER_DEBUG end)
	if not (ok and debugOn) then warn = function() end end
end

local AetherUI = { Version = "4.2.0", Flags = {}, NotificationsEnabled = true }

local Window = {}
Window.__index = Window
local Tab = {}
Tab.__index = Tab
local Windows = {}

local Theme = {
	Accent = Color3.fromRGB(214, 44, 42),
	Base = Color3.fromRGB(0, 0, 0),
	Font = Enum.Font.GothamMedium,
	FontBold = Enum.Font.GothamBold,
	Display = (function()
		local ok, font = pcall(function() return Enum.Font.FredokaOne end)
		return ok and font or Enum.Font.GothamBlack
	end)(),
	Green = Color3.fromRGB(84, 196, 68),
	Off = Color3.fromRGB(12, 16, 12),
}
local WHITE = Color3.fromRGB(255, 255, 255)
local BLACK = Color3.fromRGB(0, 0, 0)
local ROW = 34
local ROWT, ROWH = 0.55, 0.42 -- transparencia das linhas (normal / hover)
-- Gradientes derivados da cor de destaque (acompanham AetherUI.SetAccent)
local function accentTop() return Theme.Accent:Lerp(WHITE, 0.16) end
local function accentBot() return Theme.Accent:Lerp(BLACK, 0.12) end
-- Gradientes de destaque levam o atributo "AetherAccent"; ao trocar a cor varremos as janelas.
-- (Nada de tabela fraca: o wrapper Lua de uma Instance pode ser coletado e o registro esvaziaria.)
local function refreshGradients()
	local colors = ColorSequence.new(accentTop(), accentBot())
	for _, win in ipairs(Windows) do
		if win._gui then
			for _, d in ipairs(win._gui:GetDescendants()) do
				if d:IsA("UIGradient") and d:GetAttribute("AetherAccent") then d.Color = colors end
			end
		end
	end
end


----------------------------------------------------------------
-- Utilitarios
----------------------------------------------------------------
local function create(class, props, children)
	local inst = Instance.new(class)
	if inst:IsA("GuiButton") then inst.Selectable = false end
	local parent = nil
	for key, value in pairs(props or {}) do
		if key == "Parent" then
			parent = value
		else
			local ok, err = pcall(function() inst[key] = value end)
			if not ok then warn("[AetherUI] propriedade invalida " .. class .. "." .. tostring(key) .. ": " .. tostring(err)) end
		end
	end
	if children then
		for _, child in ipairs(children) do child.Parent = inst end
	end
	inst.Parent = parent
	return inst
end

local function tween(inst, time, props, style, direction)
	local t = TweenService:Create(inst, TweenInfo.new(time, style or Enum.EasingStyle.Quint, direction or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function set(inst, props, animate, time)
	if animate then
		tween(inst, time or 0.16, props)
	else
		for key, value in pairs(props) do inst[key] = value end
	end
end

local function stroke(parent, color, transparency, thickness)
	return create("UIStroke", {
		Color = color, Transparency = transparency, Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = parent,
	})
end

local function padding(parent, left, top, right, bottom)
	return create("UIPadding", {
		PaddingLeft = UDim.new(0, left), PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right), PaddingBottom = UDim.new(0, bottom), Parent = parent,
	})
end

local function pick(...)
	for i = 1, select("#", ...) do
		local value = select(i, ...)
		if value ~= nil then return value end
	end
	return nil
end

local function normalize(config)
	if typeof(config) == "table" then return config end
	return {}
end

local function toList(value)
	if value == nil then return {} end
	if typeof(value) == "table" then return value end
	return { value }
end

local function safe(callback, ...)
	if typeof(callback) ~= "function" then return end
	local ok, err = pcall(callback, ...)
	if not ok then warn("[AetherUI] " .. tostring(err)) end
end

local function redGradient(parent, top, bottom)
	local g = create("UIGradient", {
		Rotation = 90, Parent = parent,
		Color = ColorSequence.new(top or accentTop(), bottom or accentBot()),
	})
	if not top and not bottom then g:SetAttribute("AetherAccent", true) end
	return g
end

local function outline(label, thickness)
	label.TextStrokeColor3 = BLACK
	label.TextStrokeTransparency = thickness or 0.2
	return label
end

local function fmtNumber(v)
	if v == math.floor(v) then return tostring(v) end
	local s = string.format("%.3f", v)
	s = s:gsub("0+$", "")
	s = s:gsub("%.$", "")
	return s
end

local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

-- Arraste generico: began(input) pode retornar false para cancelar.
local pointerDown, pointerStart, pointerMoved = false, Vector2.zero, false
UserInputService.InputBegan:Connect(function(input)
	if isPointer(input) then
		pointerDown = true
		pointerMoved = false
		pointerStart = Vector2.new(input.Position.X, input.Position.Y)
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if pointerDown and (input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement) then
		if (Vector2.new(input.Position.X, input.Position.Y) - pointerStart).Magnitude > 8 then pointerMoved = true end
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if isPointer(input) then pointerDown = false end
end)
local function dragged() return pointerMoved end

local function bindDrag(handle, began, moved, ended, intent)
	handle.InputBegan:Connect(function(input)
		if not isPointer(input) then return end
		local deferred = intent and input.UserInputType == Enum.UserInputType.Touch
		local startPos = Vector2.new(input.Position.X, input.Position.Y)
		local scroll = intent and handle:FindFirstAncestorOfClass("ScrollingFrame") or nil
		local locked, active, cancelled = false, false, false
		local function activate()
			if began and began(input) == false then cancelled = true; return false end
			active = true
			if scroll then scroll.ScrollingEnabled = false; locked = true end
			return true
		end
		if not deferred and not activate() then return end
		local moveConn, endConn
		local function stop()
			if moveConn then moveConn:Disconnect(); moveConn = nil end
			if endConn then endConn:Disconnect(); endConn = nil end
			if locked and scroll then scroll.ScrollingEnabled = true end
			if cancelled then return end
			if not active then
				if began and began(input) == false then return end
			end
			if ended then ended(input) end
		end
		moveConn = UserInputService.InputChanged:Connect(function(changed)
			local isSame = changed == input
				or (input.UserInputType == Enum.UserInputType.MouseButton1
					and changed.UserInputType == Enum.UserInputType.MouseMovement)
			if not isSame or cancelled then return end
			local pos = Vector2.new(changed.Position.X, changed.Position.Y)
			if not active then
				local delta = pos - startPos
				if math.abs(delta.X) >= 6 and math.abs(delta.X) > math.abs(delta.Y) then
					if not activate() then return end
				elseif math.abs(delta.Y) >= 6 then
					cancelled = true
					return
				else
					return
				end
			end
			moved(pos)
		end)
		endConn = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then stop() end
		end)
	end)
end

local function makeChevron(parent, position, transparency)
	local holder = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = position,
		Size = UDim2.fromOffset(12, 12), BackgroundTransparency = 1, Parent = parent,
	})
	local arms = {}
	local specs = { { 3.5, 45 }, { 8.5, -45 } }
	for i, spec in ipairs(specs) do
		local arm = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(spec[1], 5.5),
			Size = UDim2.fromOffset(7, 2), Rotation = spec[2], BorderSizePixel = 0,
			BackgroundColor3 = WHITE, BackgroundTransparency = transparency, Parent = holder,
		})
		arms[i] = arm
	end
	return holder, arms
end

-- Coloca a ScreenGui fora do PlayerGui sempre que o executor permitir.
-- Ordem: gethui -> protect_gui + CoreGui -> RobloxGui -> CoreGui -> PlayerGui.
-- Retorna true se ficou fora do PlayerGui.
local function attachGui(gui)
	local function try(parent)
		return typeof(parent) == "Instance" and pcall(function() gui.Parent = parent end)
	end

	local ok, hidden = pcall(function() return gethui() end)
	if ok and try(hidden) then return true end

	local okCore, coreGui = pcall(getService, "CoreGui")
	if okCore and coreGui then
		local protect = nil
		if typeof(syn) == "table" and typeof(syn.protect_gui) == "function" then
			protect = syn.protect_gui
		elseif typeof(protectgui) == "function" then
			protect = protectgui
		end
		if protect and pcall(protect, gui) and try(coreGui) then return true end

		local okFind, robloxGui = pcall(function() return coreGui:FindFirstChild("RobloxGui") end)
		if okFind and try(robloxGui) then return true end
		if try(coreGui) then return true end
	end

	local player = Players.LocalPlayer
	assert(player, "[AetherUI] use a partir de um LocalScript/executor.")
	gui.Parent = player:WaitForChild("PlayerGui")
	return false
end

-- ScreenGuis criadas por execucoes anteriores, para substituir sem depender do nome.
local function guiRegistry()
	if typeof(getgenv) ~= "function" then return nil end
	local ok, registry = pcall(function()
		local env = getgenv()
		if typeof(env.__aetherGuis) ~= "table" then env.__aetherGuis = {} end
		return env.__aetherGuis
	end)
	return ok and registry or nil
end

local function newGui(name, order)
	local gui = create("ScreenGui", { ResetOnSpawn = false, DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling })
	gui.Name = HttpService:GenerateGUID(false)
	if not attachGui(gui) then gui.Name = name end
	return gui
end

----------------------------------------------------------------
-- Config: arquivo e serializacao
----------------------------------------------------------------
local function sanitizeFileName(name)
	local clean = tostring(name or "config"):gsub("[^%w%-%._]", "_")
	if clean == "" then clean = "config" end
	return clean
end

local function getFs()
	local env = nil
	if typeof(getgenv) == "function" then
		local ok, res = pcall(getgenv)
		if ok and typeof(res) == "table" then env = res end
	end
	local function fn(name)
		if env and typeof(env[name]) == "function" then return env[name] end
		local ok, res = pcall(function() return _G and _G[name] end)
		if ok and typeof(res) == "function" then return res end
		return nil
	end
	local writeFn, readFn = fn("writefile"), fn("readfile")
	if not writeFn or not readFn then return nil end
	return {
		writefile = writeFn, readfile = readFn, isfile = fn("isfile"),
		isfolder = fn("isfolder"), makefolder = fn("makefolder"),
		listfiles = fn("listfiles"), delfile = fn("delfile"),
	}
end

local function serialize(val)
	if typeof(val) == "Color3" then
		return { __aetherType = "Color3", R = math.round(val.R * 255), G = math.round(val.G * 255), B = math.round(val.B * 255) }
	end
	if typeof(val) == "table" then
		local out = {}
		for k, v in pairs(val) do out[k] = serialize(v) end
		return out
	end
	if typeof(val) == "boolean" or typeof(val) == "number" or typeof(val) == "string" then return val end
	return nil
end

local function deserialize(val)
	if typeof(val) == "table" then
		if val.__aetherType == "Color3" then
			return Color3.fromRGB(tonumber(val.R) or 255, tonumber(val.G) or 255, tonumber(val.B) or 255)
		end
		local out = {}
		for k, v in pairs(val) do out[k] = deserialize(v) end
		return out
	end
	return val
end

local function sameValue(a, b)
	if a == nil or b == nil then return a == b end
	local ok, ea = pcall(function() return HttpService:JSONEncode(serialize(a)) end)
	local ok2, eb = pcall(function() return HttpService:JSONEncode(serialize(b)) end)
	if ok and ok2 then return ea == eb end
	return a == b
end

----------------------------------------------------------------
-- Notificacoes
----------------------------------------------------------------
local notifyGui, notifyHolder

local function ensureNotify()
	if notifyGui and notifyGui.Parent then return end
	notifyGui = newGui("AetherUI_Notify", 120)
	notifyHolder = create("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.new(0, 260, 1, -28), BackgroundTransparency = 1, Parent = notifyGui,
	})
	create("UIListLayout", {
		Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = notifyHolder,
	})
end

function AetherUI.Notify(first, second)
	local config = first
	if first == AetherUI then config = second end
	if typeof(config) == "string" then config = { Title = config } end
	config = normalize(config)
	if not AetherUI.NotificationsEnabled and config.Force ~= true then
		return { Close = function() end }
	end
	ensureNotify()

	local duration = tonumber(config.Duration) or 4
	local toast = create("CanvasGroup", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Base, BackgroundTransparency = 0.25,
		GroupTransparency = 1, Parent = notifyHolder,
	})
	stroke(toast, BLACK, 0.1, 2)
	local scale = create("UIScale", { Scale = 0.92, Parent = toast })
	create("Frame", {
		Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = typeof(config.Color) == "Color3" and config.Color or Theme.Accent,
		BorderSizePixel = 0, Parent = toast,
	})
	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, Parent = toast,
	})
	padding(body, 14, 10, 12, 10)
	create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	create("TextLabel", {
		LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
		Text = tostring(config.Title or "AetherUI"), TextColor3 = WHITE, Font = Theme.FontBold,
		TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = body,
	})
	if config.Content ~= nil and tostring(config.Content) ~= "" then
		create("TextLabel", {
			LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, Text = tostring(config.Content), TextColor3 = WHITE,
			TextTransparency = 0.25, Font = Theme.Font, TextSize = 12, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = body,
		})
	end

	local closed = false
	local function close()
		if closed then return end
		closed = true
		tween(toast, 0.18, { GroupTransparency = 1 })
		tween(scale, 0.18, { Scale = 0.92 })
		task.delay(0.2, function() toast:Destroy() end)
	end
	local hit = create("TextButton", {
		Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, Text = "", ZIndex = 5, Parent = toast,
	})
	hit.MouseButton1Click:Connect(close)
	tween(toast, 0.22, { GroupTransparency = 0 })
	tween(scale, 0.26, { Scale = 1 }, Enum.EasingStyle.Back)
	if duration > 0 and duration < 1000000 then task.delay(duration, close) end
	return { Close = close }
end

function Window:Notify(config) return AetherUI.Notify(config) end

----------------------------------------------------------------
-- Tab: infraestrutura de elementos
----------------------------------------------------------------
function Tab:_next()
	self._order = self._order + 1
	return self._order
end

function Tab:_index(kind, name, instance, extra)
	table.insert(self._items, { kind = kind, name = tostring(name), instance = instance, extra = extra or "", section = kind ~= "Secao" and self._section or nil })
	if kind ~= "Secao" and self._section then
		table.insert(self._section.members, instance)
		if not self._section.open then instance.Visible = false end
	end
end

local function hoverRow(button, row)
	button.MouseEnter:Connect(function() tween(row, 0.12, { BackgroundTransparency = ROWH }) end)
	button.MouseLeave:Connect(function() tween(row, 0.16, { BackgroundTransparency = ROWT }) end)
end

local function newRow(tab, class, name, height)
	local row = create(class, {
		Name = name, LayoutOrder = tab:_next(), Size = UDim2.new(1, 0, 0, height or ROW),
		BackgroundColor3 = BLACK, BackgroundTransparency = ROWT, BorderSizePixel = 0,
		ClipsDescendants = true, Parent = tab._scroll,
	})
	if class == "TextButton" then
		row.AutoButtonColor = false
		row.Text = ""
	end
	local st = stroke(row, BLACK, 0.2, 1.5)
	return row, st
end

local function titleLabel(parent, text, rightReserve, desc)
	local hasDesc = desc ~= nil and tostring(desc) ~= ""
	local label = create("TextLabel", {
		Position = UDim2.fromOffset(12, hasDesc and 5 or 0), Size = UDim2.new(1, -(rightReserve or 24), 0, hasDesc and 18 or ROW),
		BackgroundTransparency = 1, Text = text, TextColor3 = WHITE, Font = Theme.FontBold, TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = parent,
	})
	if hasDesc then
		create("TextLabel", {
			Name = "Desc", Position = UDim2.fromOffset(12, 24), Size = UDim2.new(1, -(rightReserve or 24), 0, 16),
			BackgroundTransparency = 1, Text = tostring(desc), TextColor3 = WHITE, TextTransparency = 0.2,
			Font = Theme.Font, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd, Parent = parent,
		})
	end
	return label
end

local function rowHeight(desc)
	return (desc ~= nil and tostring(desc) ~= "") and 46 or ROW
end

local function autoFlag(tab, name)
	local win = tab._window
	local key = tab._name .. "/" .. tostring(name)
	win._flagCount[key] = (win._flagCount[key] or 0) + 1
	if win._flagCount[key] > 1 then key = key .. "#" .. win._flagCount[key] end
	return key
end

-- Registra Flag, aplica valor salvo e expoe propriedades vivas.
local function decorate(tab, config, object, kind, name, saveable, live)
	object.Type = kind
	local win = tab._window
	if saveable then
		local okDef, initialValue = pcall(function() return object:Get() end)
		table.insert(win._savables, { object = object, default = okDef and initialValue or nil, tab = tab })
	end
	local flag = config.Flag
	if flag == nil and saveable then flag = autoFlag(tab, name) end
	object.Flag = flag
	setmetatable(object, {
		__index = function(_, key)
			local getter = live and live[key]
			if getter then return getter() end
			return nil
		end,
	})
	if flag ~= nil then
		if config.Flag ~= nil and win.Flags[flag] ~= nil then
			warn("[AetherUI] Flag duplicada: " .. tostring(flag) .. " (a anterior foi substituida)")
		end
		win.Flags[flag] = object
		AetherUI.Flags[flag] = object
		local saved = win._pending and win._pending[flag]
		if saved ~= nil and saveable then
			local restored = deserialize(saved)
			if restored ~= nil then
				local before = object:Get()
				win._loading = true
				pcall(function() object:Set(restored, true) end)
				win._loading = false
				if object._emit then
					win:_queueEmit(object._emit)
				end
			end
		end
	end
	return object
end

----------------------------------------------------------------
-- Elementos
----------------------------------------------------------------
function Tab:AddSection(config)
	local text = config
	local startOpen = true
	if typeof(config) == "table" then
		text = pick(config.Text, config.Name)
		if config.Open == false or config.Collapsed == true then startOpen = false end
	end
	text = tostring(text or "Secao")
	local win = self._window
	-- estado recolhido/expandido da secao entra no arquivo de configuracao
	local secFlag = "Section/" .. self._name .. "/" .. text
	win._flagCount[secFlag] = (win._flagCount[secFlag] or 0) + 1
	if win._flagCount[secFlag] > 1 then secFlag = secFlag .. "#" .. win._flagCount[secFlag] end
	local savedOpen = win._pending and win._pending[secFlag]
	if typeof(savedOpen) == "boolean" then startOpen = savedOpen end
	local holder = create("TextButton", {
		Name = "Section", LayoutOrder = self:_next(), Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1, BorderSizePixel = 0,
		AutoButtonColor = false, Text = "", Parent = self._scroll,
	})
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder, Parent = holder,
	})
	local chevron, arms = makeChevron(holder, UDim2.new(), 0)
	chevron.AnchorPoint = Vector2.zero
	chevron.LayoutOrder = 1
	for _, arm in ipairs(arms) do arm.Size = UDim2.fromOffset(8, 3) end
	local label = outline(create("TextLabel", {
		LayoutOrder = 2, Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
		Text = text, TextColor3 = WHITE, Font = Theme.Display, TextSize = 19, Parent = holder,
	}), 0.15)
	holder.MouseEnter:Connect(function() tween(label, 0.12, { TextTransparency = 0.2 }) end)
	holder.MouseLeave:Connect(function() tween(label, 0.16, { TextTransparency = 0 }) end)
	self:_index("Secao", text, holder)
	local sec = { open = startOpen, members = {} }
	function sec.set(open, animate)
		sec.open = open
		for _, inst in ipairs(sec.members) do
			if inst.Parent then inst.Visible = open end
		end
		set(chevron, { Rotation = open and 0 or -90 }, animate, 0.2)
	end
	chevron.Rotation = startOpen and 0 or -90
	self._section = sec
	win.Flags[secFlag] = {
		Type = "State",
		Get = function() return sec.open end,
		Set = function(_, value) sec.set(value ~= false, false) end,
	}
	holder.MouseButton1Click:Connect(function()
		if dragged() then return end
		sec.set(not sec.open, true)
		win:_dirty()
	end)
	local object = { Instance = holder }
	function object:Set(value) label.Text = tostring(value) end
	object.SetText = object.Set
	function object:Destroy() holder:Destroy() end
	return decorate(self, normalize(config), object, "Section", text, false)
end

function Tab:AddLabel(config)
	if typeof(config) == "string" then config = { Text = config } end
	config = normalize(config)
	local label = create("TextLabel", {
		Name = "Label", LayoutOrder = self:_next(), Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
		Text = tostring(pick(config.Text, config.Name, "Label")), TextColor3 = WHITE, TextTransparency = 0.3,
		Font = Theme.Font, TextSize = 12, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top, Parent = self._scroll,
	})
	padding(label, 3, 3, 3, 3)
	self:_index("Texto", label.Text, label)
	local object = { Instance = label }
	function object:Set(value) label.Text = tostring(value) end
	object.SetText = object.Set
	function object:Get() return label.Text end
	function object:Destroy() label:Destroy() end
	return decorate(self, config, object, "Label", label.Text, false)
end

function Tab:AddButton(config)
	config = normalize(config)
	local name = tostring(config.Name or "Botao")
	local desc = pick(config.Description, config.Desc)
	local row, st = newRow(self, "TextButton", "Button", rowHeight(desc))
	local label = titleLabel(row, name, 90, desc)
	local pill = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(66, 22),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = row,
	})
	redGradient(pill)
	stroke(pill, BLACK, 0, 1.5)
	local pillLabel = outline(create("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = tostring(pick(config.ButtonText, config.Text, "Executar")),
		TextColor3 = WHITE, Font = Theme.Display, TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd, Parent = pill,
	}), 0.3)
	local scale = create("UIScale", { Scale = 1, Parent = pill })
	hoverRow(row, row)
	self:_index("Botao", name, row, tostring(desc or ""))
	row.MouseButton1Click:Connect(function()
		if dragged() then return end
		scale.Scale = 0.88
		tween(scale, 0.25, { Scale = 1 }, Enum.EasingStyle.Back)
		safe(config.Callback)
	end)
	local object = { Instance = row }
	function object:SetText(value) label.Text = tostring(value) end
	function object:SetButtonText(value) pillLabel.Text = tostring(value) end
	function object:Destroy() row:Destroy() end
	return decorate(self, config, object, "Button", name, false)
end

function Tab:AddToggle(config)
	config = normalize(config)
	local win = self._window
	local name = tostring(config.Name or "Toggle")
	local desc = pick(config.Description, config.Desc)
	local state = pick(config.CurrentValue, config.Default) == true
	local callback = config.Callback
	local row, st = newRow(self, "TextButton", "Toggle", rowHeight(desc))
	titleLabel(row, name, 70, desc)
	local track = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(42, 22),
		BackgroundColor3 = Theme.Off, BackgroundTransparency = 0, BorderSizePixel = 0, Parent = row,
	})
	stroke(track, BLACK, 0.1, 1.5)
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = track,
	})
	stroke(knob, BLACK, 0.4, 1)

	local function paint(animate)
		set(track, { BackgroundColor3 = state and Theme.Green or Theme.Off }, animate)
		set(knob, { Position = state and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0) }, animate)
	end
	paint(false)
	hoverRow(row, row)
	self:_index("Toggle", name, row, tostring(desc or ""))

	local object = { Instance = row }
	local function emit() safe(callback, state) end
	object._emit = emit
	function object:Get() return state end
	function object:Set(value, silent)
		value = value == true
		if value == state then return end
		state = value
		paint(true)
		win:_dirty()
		if not silent then emit() end
	end
	function object:Toggle(silent) object:Set(not state, silent) end
	function object:SetText(value) row:FindFirstChildOfClass("TextLabel").Text = tostring(value) end
	function object:Destroy() row:Destroy() end
	row.MouseButton1Click:Connect(function() if dragged() then return end object:Set(not state) end)
	return decorate(self, config, object, "Toggle", name, true, {
		CurrentValue = function() return state end,
	})
end

function Tab:AddSlider(config)
	config = normalize(config)
	local win = self._window
	local name = tostring(config.Name or "Slider")
	local desc = pick(config.Description, config.Desc)
	local range = config.Range
	local min = tonumber(pick(typeof(range) == "table" and range[1] or nil, config.Min, 0))
	local max = tonumber(pick(typeof(range) == "table" and range[2] or nil, config.Max, 100))
	if max < min then min, max = max, min end
	local step = tonumber(pick(config.Increment, config.Step, 1)) or 1
	local suffix = tostring(config.Suffix or "")
	local callback = config.Callback

	local function snap(v)
		v = math.clamp(tonumber(v) or min, min, max)
		if step > 0 then v = min + math.floor((v - min) / step + 0.5) * step end
		v = math.clamp(v, min, max)
		return math.floor(v * 10000 + 0.5) / 10000
	end
	local value = snap(pick(config.CurrentValue, config.Default, min))

	local TRACKW, BOXW = 92, 40
	local hasDesc = desc ~= nil and tostring(desc) ~= ""
	local row = newRow(self, "Frame", "Slider", hasDesc and 48 or ROW)
	local titleL = titleLabel(row, name, TRACKW + BOXW + 28)
	local cy = hasDesc and UDim2.new(0, 0, 0, 17) or UDim2.new(0, 0, 0.5, 0)
	if hasDesc then
		titleL.Position = UDim2.fromOffset(12, 6)
		titleL.Size = UDim2.new(1, -(TRACKW + BOXW + 28), 0, 22)
		create("TextLabel", {
			Position = UDim2.fromOffset(12, 33), Size = UDim2.new(1, -24, 0, 12), BackgroundTransparency = 1,
			Text = tostring(desc), TextColor3 = WHITE, TextTransparency = 0.2, Font = Theme.Font, TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
		})
	end
	local box = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -(10 + TRACKW + 4), cy.Y.Scale, cy.Y.Offset), Size = UDim2.fromOffset(BOXW, 22),
		BackgroundColor3 = Theme.Off, BorderSizePixel = 0, Parent = row,
	})
	stroke(box, BLACK, 0.1, 1.5)
	local valueLabel = create("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", TextColor3 = WHITE, Font = Theme.FontBold,
		TextSize = 12, Parent = box,
	})
	local track = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, cy.Y.Scale, cy.Y.Offset), Size = UDim2.fromOffset(TRACKW, 22),
		BackgroundColor3 = Theme.Off, BorderSizePixel = 0, ClipsDescendants = true, Parent = row,
	})
	stroke(track, BLACK, 0.1, 1.5)
	local fill = create("Frame", {
		Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.Green, BorderSizePixel = 0, Parent = track,
	})
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(12, 20),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2, Parent = track,
	})
	stroke(knob, BLACK, 0.4, 1)
	local hit = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, cy.Y.Scale, cy.Y.Offset), Size = UDim2.fromOffset(TRACKW + 12, 34),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = row,
	})
	self:_index("Slider", name, row, tostring(desc or ""))

	local function paint(animate)
		local alpha = max > min and (value - min) / (max - min) or 0
		valueLabel.Text = fmtNumber(value) .. suffix
		local knobX = math.clamp(alpha, 0, 1) * (TRACKW - 12) + 6
		set(fill, { Size = UDim2.new(0, knobX, 1, 0) }, animate, 0.08)
		set(knob, { Position = UDim2.new(0, knobX, 0.5, 0) }, animate, 0.08)
	end
	paint(false)

	local object = { Instance = row }
	local function emit() safe(callback, value) end
	object._emit = emit
	function object:Get() return value end
	function object:Set(v, silent)
		v = snap(v)
		if v == value then return end
		value = v
		paint(true)
		win:_dirty()
		if not silent then emit() end
	end
	function object:Destroy() row:Destroy() end

	local function fromPointer(pos)
		if track.AbsoluteSize.X <= 0 then return end
		local k = track.AbsoluteSize.X / TRACKW
		local width = track.AbsoluteSize.X - 12 * k
		local alpha = (pos.X - track.AbsolutePosition.X - 6 * k) / math.max(width, 1)
		object:Set(min + math.clamp(alpha, 0, 1) * (max - min))
	end
	bindDrag(hit, function(input)
		fromPointer(Vector2.new(input.Position.X, input.Position.Y))
	end, fromPointer, nil, true)
	return decorate(self, config, object, "Slider", name, true, {
		CurrentValue = function() return value end,
	})
end

----------------------------------------------------------------
-- Dropdown (simples e multiplo)
----------------------------------------------------------------
function Tab:_dropdown(config, multi, tableCallback)
	config = normalize(config)
	local win = self._window
	local name = tostring(config.Name or "Dropdown")
	local options = {}
	for i, v in ipairs(config.Options or {}) do options[i] = v end
	local callback = config.Callback
	local single = nil
	local chosen = {}
	local initial = pick(config.CurrentOption, config.Default)
	if multi then
		for _, v in ipairs(toList(initial)) do
			if table.find(options, v) then chosen[v] = true end
		end
	else
		if typeof(initial) == "table" then initial = initial[1] end
		if initial ~= nil and table.find(options, initial) then single = initial end
	end

	local open = false
	local row = newRow(self, "Frame", "Dropdown")
	local head = create("TextButton", {
		Size = UDim2.new(1, 0, 0, ROW), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = row,
	})
	local title = titleLabel(head, name, 0)
	title.Size = UDim2.new(0.5, -12, 0, ROW)
	local valueLabel = create("TextLabel", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -32, 0, 0), Size = UDim2.new(0.5, -36, 0, ROW),
		BackgroundTransparency = 1, Text = "", TextColor3 = WHITE, TextTransparency = 0.45, Font = Theme.Font,
		TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, Parent = head,
	})
	local chevron = makeChevron(head, UDim2.new(1, -18, 0.5, 0), 0.4)
	local body = create("ScrollingFrame", {
		Position = UDim2.fromOffset(0, ROW), Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = Theme.Accent,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = row,
	})
	padding(body, 8, 0, 8, 6)
	create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	table.insert(win._painters, function() body.ScrollBarImageColor3 = Theme.Accent end)

	local buttons = {}
	local object = { Instance = row }

	local function isSelected(v)
		if multi then return chosen[v] == true end
		return single ~= nil and single == v
	end
	local function getValue()
		if multi then
			local list = {}
			for _, o in ipairs(options) do
				if chosen[o] then table.insert(list, o) end
			end
			return list
		end
		return single
	end
	local function callbackValue()
		local v = getValue()
		if multi then return v end
		if tableCallback then return v ~= nil and { v } or {} end
		return v
	end
	local function bodyHeight()
		return math.max(math.min(#options, 5), 1) * 28 + 6
	end
	local function paintValue()
		if multi then
			local names = {}
			for _, o in ipairs(getValue()) do table.insert(names, tostring(o)) end
			valueLabel.Text = #names > 0 and table.concat(names, ", ") or "-"
		else
			valueLabel.Text = single ~= nil and tostring(single) or "-"
		end
	end
	local function paintOptions(animate)
		for i, entry in ipairs(buttons) do
			local selected = isSelected(options[i])
			set(entry.button, { TextTransparency = selected and 0 or 0.4 }, animate)
			entry.dot.Visible = selected
		end
	end
	local function resize(animate)
		body.Size = UDim2.new(1, 0, 0, bodyHeight())
		set(row, { Size = UDim2.new(1, 0, 0, open and (ROW + bodyHeight()) or ROW) }, animate, 0.22)
		set(chevron, { Rotation = open and 180 or 0 }, animate, 0.2)
	end
	local function emit() safe(callback, callbackValue()) end
	object._emit = emit
	local function changed(silent)
		paintValue()
		paintOptions(true)
		win:_dirty()
		if not silent then emit() end
	end

	local function rebuild()
		for _, entry in ipairs(buttons) do entry.button:Destroy() end
		buttons = {}
		for i, option in ipairs(options) do
			local button = create("TextButton", {
				LayoutOrder = i, Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = WHITE, BackgroundTransparency = 1,
				AutoButtonColor = false, Text = tostring(option), TextColor3 = WHITE, TextTransparency = 0.4,
				Font = Theme.Font, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, Parent = body,
			})
			padding(button, 10, 0, 22, 0)
			local dot = create("Frame", {
				AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 12, 0.5, 0), Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Visible = false, Parent = button,
			})
			button.MouseEnter:Connect(function() tween(button, 0.1, { BackgroundTransparency = 0.94 }) end)
			button.MouseLeave:Connect(function() tween(button, 0.14, { BackgroundTransparency = 1 }) end)
			button.MouseButton1Click:Connect(function()
				if dragged() then return end
				if multi then
					if chosen[option] then chosen[option] = nil else chosen[option] = true end
					changed(false)
				else
					single = option
					changed(false)
					object:Close()
				end
			end)
			buttons[i] = { button = button, dot = dot }
		end
		paintValue()
		paintOptions(false)
		resize(false)
	end
	table.insert(win._painters, function()
		for _, entry in ipairs(buttons) do entry.dot.BackgroundColor3 = Theme.Accent end
	end)

	function object:Get() return getValue() end
	function object:Set(value, silent)
		local before = getValue()
		if multi then
			chosen = {}
			for _, v in ipairs(toList(value)) do
				if table.find(options, v) then chosen[v] = true end
			end
		else
			if typeof(value) == "table" then value = value[1] end
			if value == nil then single = nil
			elseif table.find(options, value) then single = value
			else return end
		end
		if sameValue(before, getValue()) then return end
		changed(silent)
	end
	function object:Clear(silent)
		if multi then object:Set({}, silent) else object:Set(nil, silent) end
	end
	function object:Refresh(newOptions)
		options = {}
		for i, v in ipairs(newOptions or {}) do options[i] = v end
		if multi then
			for key in pairs(chosen) do
				if not table.find(options, key) then chosen[key] = nil end
			end
		elseif single ~= nil and not table.find(options, single) then
			single = nil
		end
		rebuild()
	end
	function object:Open() open = true; resize(true) end
	function object:Close() open = false; resize(true) end
	function object:IsOpen() return open end
	object.SetOptions = object.Refresh
	function object:Destroy() row:Destroy() end
	head.MouseButton1Click:Connect(function()
		if dragged() then return end
		if open then object:Close() else object:Open() end
	end)
	hoverRow(head, row)
	rebuild()

	local extra = {}
	for _, o in ipairs(options) do table.insert(extra, tostring(o)) end
	self:_index(multi and "Multi-selecao" or "Dropdown", name, row, table.concat(extra, " "))
	return decorate(self, config, object, "Dropdown", name, true, {
		CurrentValue = function() return getValue() end,
		CurrentOption = function()
			local v = getValue()
			if multi then return v end
			return v ~= nil and { v } or {}
		end,
	})
end

function Tab:AddDropdown(config) return self:_dropdown(config, false, false) end
function Tab:AddMultiDropdown(config) return self:_dropdown(config, true, false) end

----------------------------------------------------------------
-- RadioGroup
----------------------------------------------------------------
function Tab:AddRadioGroup(config)
	config = normalize(config)
	local win = self._window
	local name = tostring(config.Name or "Opcoes")
	local options = {}
	for i, v in ipairs(config.Options or {}) do options[i] = v end
	local callback = config.Callback
	local selected = pick(config.CurrentOption, config.CurrentValue, config.Default)
	if typeof(selected) == "table" then selected = selected[1] end
	if selected ~= nil and not table.find(options, selected) then selected = nil end

	local row = newRow(self, "Frame", "RadioGroup")
	titleLabel(row, name, 24)
	local holder = create("Frame", {
		Position = UDim2.fromOffset(0, ROW), Size = UDim2.new(1, 0, 1, -ROW), BackgroundTransparency = 1, Parent = row,
	})
	padding(holder, 8, 0, 8, 6)
	create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = holder })

	local entries = {}
	local object = { Instance = row }

	local function paint(animate)
		for i, entry in ipairs(entries) do
			local on = selected ~= nil and options[i] == selected
			set(entry.button, { TextTransparency = on and 0 or 0.4 }, animate)
			set(entry.ring, { Color = on and Theme.Accent or WHITE, Transparency = on and 0 or 0.6 }, animate)
			set(entry.dot, { BackgroundTransparency = on and 0 or 1 }, animate)
		end
	end
	local function emit() safe(callback, selected) end
	object._emit = emit
	local function build()
		for _, entry in ipairs(entries) do entry.button:Destroy() end
		entries = {}
		for i, option in ipairs(options) do
			local button = create("TextButton", {
				LayoutOrder = i, Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = WHITE, BackgroundTransparency = 1,
				AutoButtonColor = false, Text = tostring(option), TextColor3 = WHITE, TextTransparency = 0.4,
				Font = Theme.Font, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, Parent = holder,
			})
			padding(button, 30, 0, 8, 0)
			local circle = create("Frame", {
				AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -20, 0.5, 0), Size = UDim2.fromOffset(12, 12),
				BackgroundTransparency = 1, Parent = button,
			})
			local ring = stroke(circle, WHITE, 0.6, 1.5)
			local dot = create("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = circle,
			})
			button.MouseEnter:Connect(function() tween(button, 0.1, { BackgroundTransparency = 0.94 }) end)
			button.MouseLeave:Connect(function() tween(button, 0.14, { BackgroundTransparency = 1 }) end)
			button.MouseButton1Click:Connect(function() if dragged() then return end object:Set(option) end)
			entries[i] = { button = button, ring = ring, dot = dot }
		end
		row.Size = UDim2.new(1, 0, 0, ROW + #options * 28 + 6)
		paint(false)
	end
	table.insert(win._painters, function()
		for _, entry in ipairs(entries) do entry.dot.BackgroundColor3 = Theme.Accent end
		paint(false)
	end)

	function object:Get() return selected end
	function object:Set(value, silent)
		if typeof(value) == "table" then value = value[1] end
		if value ~= nil and not table.find(options, value) then return end
		if value == selected then return end
		selected = value
		paint(true)
		win:_dirty()
		if not silent then emit() end
	end
	function object:Clear(silent) object:Set(nil, silent) end
	function object:Refresh(newOptions)
		options = {}
		for i, v in ipairs(newOptions or {}) do options[i] = v end
		if selected ~= nil and not table.find(options, selected) then selected = nil end
		build()
	end
	object.SetOptions = object.Refresh
	function object:Destroy() row:Destroy() end
	build()

	local extra = {}
	for _, o in ipairs(options) do table.insert(extra, tostring(o)) end
	self:_index("Opcoes", name, row, table.concat(extra, " "))
	return decorate(self, config, object, "RadioGroup", name, true, {
		CurrentValue = function() return selected end,
		CurrentOption = function() return selected end,
	})
end

----------------------------------------------------------------
-- ColorPicker
----------------------------------------------------------------
function Tab:AddColorPicker(config)
	config = normalize(config)
	local win = self._window
	local name = tostring(config.Name or "Cor")
	local callback = config.Callback
	local start = pick(config.Color, config.Default)
	if typeof(start) ~= "Color3" then start = WHITE end
	local h, s, v = start:ToHSV()
	local open = false
	local BODY = 8 + 110 + 8 + 12 + 8 + 18 + 8

	local row = newRow(self, "Frame", "ColorPicker")
	local head = create("TextButton", {
		Size = UDim2.new(1, 0, 0, ROW), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = row,
	})
	titleLabel(head, name, 60)
	local swatch = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(28, 16),
		BackgroundColor3 = start, BorderSizePixel = 0, Parent = head,
	})
	stroke(swatch, WHITE, 0.6)

	local sv = create("TextButton", {
		Position = UDim2.fromOffset(12, ROW + 8), Size = UDim2.new(1, -24, 0, 110),
		BackgroundColor3 = Color3.fromHSV(h, 1, 1), Text = "", AutoButtonColor = false, BorderSizePixel = 0, Parent = row,
	})
	local whiteLayer = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = sv })
	create("UIGradient", { Transparency = NumberSequence.new(0, 1), Parent = whiteLayer })
	local blackLayer = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BorderSizePixel = 0, Parent = sv })
	create("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0), Parent = blackLayer })
	local svCursor = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, Parent = sv,
	})
	stroke(svCursor, WHITE, 0, 2)

	local hue = create("TextButton", {
		Position = UDim2.fromOffset(12, ROW + 8 + 110 + 8), Size = UDim2.new(1, -24, 0, 12),
		BackgroundColor3 = WHITE, Text = "", AutoButtonColor = false, BorderSizePixel = 0, Parent = row,
	})
	local stops = {}
	for i = 0, 6 do table.insert(stops, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6 == 1 and 0.9999 or i / 6, 1, 1))) end
	create("UIGradient", { Color = ColorSequence.new(stops), Parent = hue })
	local hueCursor = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(6, 16),
		BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = hue,
	})
	stroke(hueCursor, WHITE, 0.6)

	local hex = create("TextLabel", {
		Position = UDim2.fromOffset(12, ROW + 8 + 110 + 8 + 12 + 8), Size = UDim2.new(1, -24, 0, 18),
		BackgroundTransparency = 1, Text = "", TextColor3 = WHITE, TextTransparency = 0.4, Font = Theme.Font,
		TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
	})
	local chevron = makeChevron(head, UDim2.new(1, -50, 0.5, 0), 0.4)

	local object = { Instance = row }
	local function current() return Color3.fromHSV(h, s, v) end
	local function paint()
		local c = current()
		swatch.BackgroundColor3 = c
		sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		svCursor.Position = UDim2.new(s, 0, 1 - v, 0)
		hueCursor.Position = UDim2.new(h, 0, 0.5, 0)
		hex.Text = string.format("#%02X%02X%02X", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
	end
	paint()
	local function emit() safe(callback, current()) end
	object._emit = emit
	local function changed(silent)
		paint()
		win:_dirty()
		if not silent then emit() end
	end
	local function resize(animate)
		set(row, { Size = UDim2.new(1, 0, 0, open and (ROW + BODY) or ROW) }, animate, 0.22)
		set(chevron, { Rotation = open and 180 or 0 }, animate, 0.2)
	end

	bindDrag(sv, function(input)
		local p = Vector2.new(input.Position.X, input.Position.Y)
		s = math.clamp((p.X - sv.AbsolutePosition.X) / math.max(sv.AbsoluteSize.X, 1), 0, 1)
		v = 1 - math.clamp((p.Y - sv.AbsolutePosition.Y) / math.max(sv.AbsoluteSize.Y, 1), 0, 1)
		changed(false)
	end, function(p)
		s = math.clamp((p.X - sv.AbsolutePosition.X) / math.max(sv.AbsoluteSize.X, 1), 0, 1)
		v = 1 - math.clamp((p.Y - sv.AbsolutePosition.Y) / math.max(sv.AbsoluteSize.Y, 1), 0, 1)
		changed(false)
	end, true)
	bindDrag(hue, function(input)
		h = math.clamp((input.Position.X - hue.AbsolutePosition.X) / math.max(hue.AbsoluteSize.X, 1), 0, 1)
		changed(false)
	end, function(p)
		h = math.clamp((p.X - hue.AbsolutePosition.X) / math.max(hue.AbsoluteSize.X, 1), 0, 1)
		changed(false)
	end, true)

	function object:Get() return current() end
	function object:Set(color, silent)
		if typeof(color) ~= "Color3" then return end
		local before = current()
		h, s, v = color:ToHSV()
		if sameValue(before, current()) then paint(); return end
		changed(silent)
	end
	function object:Open() open = true; resize(true) end
	function object:Close() open = false; resize(true) end
	function object:IsOpen() return open end
	function object:Destroy() row:Destroy() end
	head.MouseButton1Click:Connect(function()
		if dragged() then return end
		if open then object:Close() else object:Open() end
	end)
	hoverRow(head, row)
	self:_index("Cor", name, row)
	return decorate(self, config, object, "ColorPicker", name, true, {
		CurrentValue = function() return current() end,
		Color = function() return current() end,
		CurrentColor = function() return current() end,
	})
end

-- Aliases estilo Rayfield (Create*)
function Tab:CreateSection(config) return self:AddSection(config) end
function Tab:CreateLabel(config) return self:AddLabel(config) end
function Tab:CreateButton(config) return self:AddButton(config) end
function Tab:CreateToggle(config) return self:AddToggle(config) end
function Tab:CreateSlider(config) return self:AddSlider(config) end
function Tab:CreateRadioGroup(config) return self:AddRadioGroup(config) end
function Tab:CreateColorPicker(config) return self:AddColorPicker(config) end
function Tab:CreateMultiDropdown(config) return self:_dropdown(config, true, true) end
-- No estilo Rayfield o Callback do dropdown recebe SEMPRE uma tabela de opcoes.
function Tab:CreateDropdown(config)
	config = normalize(config)
	return self:_dropdown(config, config.MultipleOptions == true, true)
end

----------------------------------------------------------------
-- Window: abas, busca, estados
----------------------------------------------------------------
function Window:_queueEmit(fn)
	table.insert(self._emitQueue, fn)
	if self._emitScheduled then return end
	self._emitScheduled = true
	task.defer(function()
		self._emitScheduled = false
		local queue = self._emitQueue
		self._emitQueue = {}
		for _, f in ipairs(queue) do f() end
	end)
end

function Window:_repaint()
	for _, painter in ipairs(self._painters) do painter() end
	for _, tab in ipairs(self._tabs) do tab:_paint(false) end
end

function Window:_present(page)
	local old = self._shown
	if old == page then return end
	self._shown = page
	if old then
		old.token = old.token + 1
		local token = old.token
		tween(old.group, 0.12, { GroupTransparency = 1 })
		task.delay(0.13, function()
			if old.token == token then old.group.Visible = false end
		end)
	end
	if page then
		page.token = page.token + 1
		page.group.Visible = true
		page.group.GroupTransparency = 1
		page.group.Position = UDim2.fromOffset(0, 10)
		tween(page.group, 0.24, { GroupTransparency = 0, Position = UDim2.new() })
	end
end

function Tab:_paint(animate)
	local active = self._window._active == self
	set(self._fill, {
		BackgroundColor3 = active and WHITE or Color3.fromRGB(222, 222, 222),
	}, animate)
	set(self._stroke, { Color = active and WHITE or BLACK }, animate)
	if self._icon then set(self._icon, { ImageTransparency = active and 0 or 0.2 }, animate) end
end

local function resolveTab(win, target)
	if typeof(target) == "table" and getmetatable(target) == Tab then return target end
	if typeof(target) == "number" then return win._tabs[target] end
	if typeof(target) == "string" then
		for _, tab in ipairs(win._tabs) do
			if tab._name == target then return tab end
		end
	end
	return nil
end

function Window:SelectTab(target)
	local tab = resolveTab(self, target)
	if not tab then return end
	self._active = tab
	for _, t in ipairs(self._tabs) do t:_paint(true) end
	if self._searchBox.Text ~= "" then self._searchBox.Text = "" end
	self:_present(tab._page)
end

function Window:_placeTab(tab, index)
	-- Abas alternam de lado: 1 esquerda, 2 direita, 3 esquerda (abaixo da 1)...
	local col = (index % 2 == 1) and self._cols[1] or self._cols[2]
	tab._button.Parent = col
	tab._button.LayoutOrder = index
end

function Window:_buildTab(name, icon, isSettings)
	name = tostring(name or "Aba")
	local tab = setmetatable({}, Tab)
	tab._window = self
	tab._name = name
	tab._order = 0
	tab._items = {}

	local index = #self._tabs + 1
	local hasIcon = (typeof(icon) == "number") or (typeof(icon) == "string" and (icon:find("rbxassetid") or icon:find("http")))
	-- O UIGradient tinge o proprio objeto (inclusive o texto). Por isso o gradiente vai
	-- num Frame de fundo e o texto fica num TextLabel irmao, sempre branco.
	local button = create("TextButton", {
		Name = name, LayoutOrder = index, Size = UDim2.new(1, 0, 0, 27), BackgroundTransparency = 1,
		AutoButtonColor = false, Text = "", Parent = self._cols[1],
	})
	local fill = create("Frame", {
		Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = button,
	})
	redGradient(fill)
	tab._fill = fill
	tab._stroke = stroke(fill, BLACK, 0, 2)
	local label = outline(create("TextLabel", {
		Name = "Label", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = name, TextColor3 = WHITE,
		Font = Theme.Display, TextSize = 14, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 3, Parent = button,
	}), 0.1)
	padding(label, hasIcon and 20 or 3, 0, 3, 0)
	if hasIcon then
		tab._icon = create("ImageLabel", {
			AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(13, 13),
			BackgroundTransparency = 1, Image = typeof(icon) == "number" and ("rbxassetid://" .. icon) or icon,
			ImageTransparency = 0.2, ZIndex = 3, Parent = button,
		})
	end
	tab._button = button
	local pop = create("UIScale", { Scale = 0, Parent = button })
	task.delay((index - 1) * 0.04, function()
		if pop.Parent then tween(pop, 0.3, { Scale = 1 }, Enum.EasingStyle.Back) end
	end)

	local group = create("CanvasGroup", {
		Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1,
		Visible = false, Parent = self._content,
	})
	tab._scroll = create("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		ScrollBarImageColor3 = Color3.fromRGB(215, 215, 215), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = group,
	})
	padding(tab._scroll, 9, 6, 9, 14)
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = tab._scroll })
	tab._page = { group = group, token = 0 }

	button.MouseEnter:Connect(function()
		if self._active ~= tab then tween(tab._fill, 0.12, { BackgroundColor3 = WHITE }) end
	end)
	button.MouseLeave:Connect(function()
		if self._active ~= tab then tab:_paint(true) end
	end)
	button.MouseButton1Click:Connect(function() self:SelectTab(tab) end)

	table.insert(self._tabs, tab)
	self:_placeTab(tab, index)
	tab:_paint(false)
	if not self._active and not isSettings then self:SelectTab(tab) end
	return tab
end

function Window:AddTab(name, icon)
	local cfg = name
	if typeof(cfg) == "table" then name = pick(cfg.Name, cfg.Title); icon = pick(cfg.Icon, icon) end
	-- a aba Configuracoes sempre fica por ultimo
	local settings = self._settingsTab
	if settings then
		local idx = table.find(self._tabs, settings)
		if idx then table.remove(self._tabs, idx) end
	end
	local tab = self:_buildTab(name, icon, false)
	if settings then
		table.insert(self._tabs, settings)
		for i, t in ipairs(self._tabs) do self:_placeTab(t, i) end
	end
	return tab
end

function Window:CreateTab(name, icon) return self:AddTab(name, icon) end

-- Busca global ---------------------------------------------------
local function flash(instance)
	local overlay = create("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.65,
		BorderSizePixel = 0, ZIndex = 20, Parent = instance,
	})
	tween(overlay, 0.9, { BackgroundTransparency = 1 })
	task.delay(0.95, function() overlay:Destroy() end)
end

function Window:_goTo(item, tab)
	self:SelectTab(tab)
	if item.section and not item.section.open then item.section.set(true, false) end
	task.spawn(function()
		task.wait(0.08)
		if self._destroyed or not item.instance.Parent then return end
		local scroll = tab._scroll
		local y = item.instance.AbsolutePosition.Y - scroll.AbsolutePosition.Y + scroll.CanvasPosition.Y - 8
		tween(scroll, 0.25, { CanvasPosition = Vector2.new(0, math.max(0, y)) })
		flash(item.instance)
	end)
end

function Window:_search(query)
	query = string.lower((tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", "")))
	if query == "" then
		self:_present(self._active and self._active._page or nil)
		return
	end
	for _, child in ipairs(self._results:GetChildren()) do
		if child:IsA("GuiObject") then child:Destroy() end
	end
	local nameMatches, otherMatches = {}, {}
	for _, tab in ipairs(self._tabs) do
		for _, item in ipairs(tab._items) do
			local lname = string.lower(item.name)
			if string.find(lname, query, 1, true) then
				table.insert(nameMatches, { item = item, tab = tab })
			elseif string.find(string.lower(item.extra .. " " .. tab._name), query, 1, true) then
				table.insert(otherMatches, { item = item, tab = tab })
			end
		end
	end
	for _, m in ipairs(otherMatches) do table.insert(nameMatches, m) end

	local count = 0
	for i, match in ipairs(nameMatches) do
		if i > 40 then break end
		count = count + 1
		local button = create("TextButton", {
			LayoutOrder = i, Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = BLACK, BackgroundTransparency = ROWT,
			AutoButtonColor = false, Text = "", Parent = self._results,
		})
		stroke(button, BLACK, 0.2, 1.5)
		create("TextLabel", {
			Position = UDim2.fromOffset(12, 4), Size = UDim2.new(1, -24, 0, 18), BackgroundTransparency = 1,
			Text = match.item.name, TextColor3 = WHITE, Font = Theme.FontBold, TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = button,
		})
		create("TextLabel", {
			Position = UDim2.fromOffset(12, 21), Size = UDim2.new(1, -24, 0, 14), BackgroundTransparency = 1,
			Text = match.tab._name .. "  -  " .. match.item.kind, TextColor3 = WHITE, TextTransparency = 0.5,
			Font = Theme.Font, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, Parent = button,
		})
		button.MouseEnter:Connect(function() tween(button, 0.1, { BackgroundTransparency = ROWH }) end)
		button.MouseLeave:Connect(function() tween(button, 0.14, { BackgroundTransparency = ROWT }) end)
		button.MouseButton1Click:Connect(function() if dragged() then return end self:_goTo(match.item, match.tab) end)
	end
	if count == 0 then
		create("TextLabel", {
			Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Text = "Nenhum resultado", TextColor3 = WHITE,
			TextTransparency = 0.5, Font = Theme.Font, TextSize = 12, Parent = self._results,
		})
	end
	self:_present(self._resultsPage)
end

-- Estado: minimizar / restaurar / fechar --------------------------
local function clampCenter(pos, size, view, topMargin)
	local cx = pos.X.Scale * view.X + pos.X.Offset
	local cy = pos.Y.Scale * view.Y + pos.Y.Offset
	local hw, hh = size.X / 2, size.Y / 2
	local nx = math.clamp(cx, math.min(hw, view.X / 2), math.max(view.X - hw, view.X / 2))
	local ny = math.clamp(cy, math.min(hh + (topMargin or 0), view.Y / 2), math.max(view.Y - hh, view.Y / 2))
	return UDim2.new(pos.X.Scale, pos.X.Offset + (nx - cx), pos.Y.Scale, pos.Y.Offset + (ny - cy))
end

function Window:_view()
	local size = self._gui.AbsoluteSize
	if size.X < 1 or size.Y < 1 then
		local cam = workspace.CurrentCamera
		return cam and cam.ViewportSize or Vector2.new(1280, 720)
	end
	return size
end

function Window:Minimize()
	if self._state ~= "Open" then return end
	self._state = "Minimized"
	self:_saveNow()
	self._token = self._token + 1
	local token = self._token
	if not self._ballPos then
		local center = self._win.AbsolutePosition + self._win.AbsoluteSize / 2
		self._ballPos = UDim2.fromOffset(center.X, center.Y)
	end
	self._ball.Position = self._ballPos
	tween(self._scale, 0.18, { Scale = 0.92 * self._userScale })
	tween(self._win, 0.18, { GroupTransparency = 1 })
	task.delay(0.19, function()
		if self._token ~= token then return end
		self._win.Visible = false
		self._ball.Visible = true
		if not self._hud then self._ballScale.Scale = 0 end
		tween(self._ballScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
end

function Window:Restore()
	if self._state ~= "Minimized" then return end
	self._state = "Open"
	self:_saveNow()
	self._token = self._token + 1
	local token = self._token
	if not self._hud then tween(self._ballScale, 0.14, { Scale = 0 }) end
	task.delay(0.15, function()
		if self._token ~= token then return end
		if not self._hud then self._ball.Visible = false end
		self._win.Visible = true
		self._win.GroupTransparency = 1
		self._scale.Scale = 0.94 * self._userScale
		tween(self._win, 0.22, { GroupTransparency = 0 })
		tween(self._scale, 0.26, { Scale = self._userScale })
	end)
end

function Window:Toggle()
	if self._state == "Open" then self:Minimize() elseif self._state == "Minimized" then self:Restore() end
end

function Window:Close()
	if self._state == "Closed" then return end
	self._state = "Closed"
	self._token = self._token + 1
	safe(self._onClose)
	tween(self._scale, 0.18, { Scale = 0.92 * self._userScale })
	tween(self._win, 0.18, { GroupTransparency = 1 })
	tween(self._ballScale, 0.14, { Scale = 0 })
	task.delay(0.2, function() self:Destroy() end)
end

function Window:Destroy()
	if self._destroyed then return end
	self._destroyed = true
	self._state = "Closed"
	if self._saveQueued and self._autosave then pcall(function() self:SaveConfig() end) end
	for _, conn in ipairs(self._conns) do conn:Disconnect() end
	self._conns = {}
	for i, w in ipairs(Windows) do
		if w == self then table.remove(Windows, i) break end
	end
	if self._gui then self._gui:Destroy() end
end

-- Maior escala em que a janela inteira (paineis + abas + busca) ainda cabe na tela.
function Window:_maxScale()
	local view = self:_view()
	local fit = math.min(view.X / self._rootW, view.Y / self._rootH)
	return math.clamp(fit, 0.5, 2)
end

function Window:SetUIScale(percent, fromSlider)
	local maxPct = math.floor(self:_maxScale() * 100)
	percent = math.clamp(math.floor((tonumber(percent) or 100) + 0.5), 50, maxPct)
	self._userScale = percent / 100
	if self._state == "Open" and self._scale then
		self._scale.Scale = self._userScale
		-- mantem a janela dentro da tela depois de crescer
		local size = Vector2.new(self._rootW, self._rootH) * self._userScale
		self._win.Position = clampCenter(self._win.Position, size, self:_view(), 0)
	end
	-- mantem o slider igual ao valor realmente aplicado (inclusive quando foi limitado pela tela)
	local slider = self._sizeSlider
	if slider and slider:Get() ~= percent then slider:Set(percent, true) end
end
function Window:GetUIScale() return self._userScale * 100 end

function Window:SetHud(on)
	on = on == true
	self._hud = on
	if not self._ball then return end
	if on then
		self._ball.Visible = true
		tween(self._ballScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
	elseif self._state == "Open" then
		tween(self._ballScale, 0.14, { Scale = 0 })
		task.delay(0.15, function()
			if not self._hud and self._state == "Open" and self._ball then self._ball.Visible = false end
		end)
	end
end

function Window:SetTitle(text)
	self._title = tostring(text)
	self._titleLabel.Text = self._title
	if self._ballLabel then self._ballLabel.Text = string.upper(string.sub(self._title, 1, 1)) end
end

function Window:SetAccent(color) AetherUI.SetAccent(color) end
function Window:GetAccent() return Theme.Accent end

function AetherUI.SetAccent(first, second)
	local color = first
	if first == AetherUI then color = second end
	if typeof(color) ~= "Color3" then return end
	Theme.Accent = color
	refreshGradients()
	for _, win in ipairs(Windows) do win:_repaint() end
end
function AetherUI.GetAccent() return Theme.Accent end

----------------------------------------------------------------
-- Config (salvar / carregar)
----------------------------------------------------------------
function Window:_resolvePath(fileName)
	local folder = sanitizeFileName(self._configFolder)
	local file = sanitizeFileName(fileName or self._configFile)
	if not string.find(string.lower(file), "%.json$") then file = file .. ".json" end
	return folder, folder .. "/" .. file
end

function Window:_dirty()
	if self._loading or not self._autosave or self._destroyed then return end
	if self._saveQueued then return end
	self._saveQueued = true
	task.delay(0.5, function()
		if not self._saveQueued then return end
		self._saveQueued = false
		if not self._destroyed then pcall(function() self:SaveConfig() end) end
	end)
end

-- Salva agora (sem debounce): usado em minimizar/restaurar, para nao perder o estado se o jogo fechar.
function Window:_saveNow()
	if not self._autosave or self._destroyed or self._loading then return end
	self._saveQueued = false
	pcall(function() self:SaveConfig() end)
end

function Window:ExportConfig(asTable)
	local payload = { Version = AetherUI.Version, Flags = {} }
	for flag, obj in pairs(self.Flags) do
		if obj.Type ~= "Label" and obj.Type ~= "Section" and obj.Type ~= "Button" and typeof(obj.Get) == "function" then
			local ok, value = pcall(function() return obj:Get() end)
			if ok and value ~= nil then payload.Flags[tostring(flag)] = serialize(value) end
		end
	end
	if asTable then return payload end
	local ok, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
	return ok and encoded or "{}"
end

function Window:ImportConfig(dataOrJson, silent)
	local decoded = dataOrJson
	if typeof(dataOrJson) == "string" then
		local ok, res = pcall(function() return HttpService:JSONDecode(dataOrJson) end)
		if not ok or typeof(res) ~= "table" then return false, "JSON invalido ou corrompido." end
		decoded = res
	end
	if typeof(decoded) ~= "table" then return false, "Formato de configuracao invalido." end
	local flags = typeof(decoded.Flags) == "table" and decoded.Flags or decoded
	local applied = 0
	self._loading = true
	for flag, raw in pairs(flags) do
		local obj = self.Flags[flag]
		if obj and typeof(obj.Set) == "function" then
			local value = deserialize(raw)
			if value ~= nil then
				pcall(function() obj:Set(value, silent == true) end)
				applied = applied + 1
			end
		end
	end
	self._loading = false
	self._pending = flags
	return true, applied
end

function Window:SaveConfig(fileName)
	local fs = getFs()
	if not fs then return false, "writefile/readfile indisponivel neste ambiente; use ExportConfig()." end
	local folder, fullPath = self:_resolvePath(fileName)
	local json = self:ExportConfig(false)
	local ok, err = pcall(function()
		if fs.makefolder and (not fs.isfolder or not fs.isfolder(folder)) then fs.makefolder(folder) end
		fs.writefile(fullPath, json)
	end)
	if not ok then return false, tostring(err) end
	return true, fullPath
end

function Window:_readFile(fileName)
	local fs = getFs()
	if not fs then return nil end
	local _, fullPath = self:_resolvePath(fileName)
	if fs.isfile then
		local ok, exists = pcall(fs.isfile, fullPath)
		if ok and exists ~= true then return nil end
	end
	local okRead, content = pcall(fs.readfile, fullPath)
	if not okRead or typeof(content) ~= "string" then return nil end
	local okDec, decoded = pcall(function() return HttpService:JSONDecode(content) end)
	if okDec and typeof(decoded) == "table" then return decoded end
	return nil
end

function Window:LoadConfig(fileName, silent)
	if not getFs() then return false, "readfile indisponivel neste ambiente; use ImportConfig()." end
	local data = self:_readFile(fileName)
	if not data then return false, "Arquivo de configuracao nao encontrado ou invalido." end
	local ok, detail = self:ImportConfig(data, silent)
	if not ok then return false, detail end
	local _, fullPath = self:_resolvePath(fileName)
	return true, fullPath
end

function Window:DeleteConfig(fileName)
	local fs = getFs()
	if not fs or not fs.delfile then return false, "delfile indisponivel neste ambiente." end
	local _, fullPath = self:_resolvePath(fileName)
	if fs.isfile and not fs.isfile(fullPath) then return false, "Arquivo nao existe: " .. fullPath end
	local ok, err = pcall(fs.delfile, fullPath)
	if not ok then return false, tostring(err) end
	return true, fullPath
end

function Window:ListConfigs()
	local fs = getFs()
	if not fs or not fs.listfiles then return {} end
	local folder = sanitizeFileName(self._configFolder)
	if fs.isfolder and not fs.isfolder(folder) then return {} end
	local ok, items = pcall(fs.listfiles, folder)
	if not ok or typeof(items) ~= "table" then return {} end
	local names = {}
	for _, entry in ipairs(items) do
		local base = tostring(entry):match("([^/\\]+)$") or tostring(entry)
		base = base:gsub("%.json$", "")
		if base ~= "" then table.insert(names, base) end
	end
	return names
end

function Window:SaveConfiguration(fileName) return self:SaveConfig(fileName) end
function Window:LoadConfiguration(fileName, silent) return self:LoadConfig(fileName, silent) end
function Window:DeleteConfiguration(fileName) return self:DeleteConfig(fileName) end
function Window:ListConfigurations() return self:ListConfigs() end

----------------------------------------------------------------
-- Protecoes: Anti-AFK e Anti-Kick
-- Anti-Kick atua so no CLIENTE: bloqueia Player:Kick / game:Shutdown chamados por scripts
-- locais do jogo. Kick disparado pelo SERVIDOR nao pode ser bloqueado daqui.
----------------------------------------------------------------
local function envFn(name)
	local env = nil
	if typeof(getgenv) == "function" then
		local ok, res = pcall(getgenv)
		if ok and typeof(res) == "table" then env = res end
	end
	if env and typeof(env[name]) == "function" then return env[name] end
	local ok, res = pcall(function() return _G and _G[name] end)
	if ok and typeof(res) == "function" then return res end
	return nil
end

local VirtualUser = nil
local function loadVirtualUser()
	if not VirtualUser then
		local ok, service = pcall(getService, "VirtualUser")
		if ok then VirtualUser = service end
	end
	return VirtualUser
end

local AntiAFK = { Enabled = false, Conns = {}, Token = 0, LastInput = os.clock(), Pulses = 0 }

local function afkPulse()
	if not VirtualUser then return false end
	local ok = pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new())
	end)
	if ok then AntiAFK.Pulses = AntiAFK.Pulses + 1 end
	return ok
end

function AetherUI.SetAntiAFK(first, second)
	if first == AetherUI then first = second end
	local on = first == true
	AntiAFK.Enabled = on
	AntiAFK.Token = AntiAFK.Token + 1
	local token = AntiAFK.Token
	for _, c in ipairs(AntiAFK.Conns) do c:Disconnect() end
	AntiAFK.Conns = {}
	if not on then return true end
	local player = Players.LocalPlayer
	if not player then return false, "LocalPlayer indisponivel" end
	if not loadVirtualUser() then return false, "VirtualUser indisponivel" end
	AntiAFK.LastInput = os.clock()
	table.insert(AntiAFK.Conns, player.Idled:Connect(function()
		if AntiAFK.Enabled then afkPulse() end
	end))
	local function touch() AntiAFK.LastInput = os.clock() end
	table.insert(AntiAFK.Conns, UserInputService.InputBegan:Connect(touch))
	table.insert(AntiAFK.Conns, UserInputService.InputChanged:Connect(touch))
	-- Reforco: o kick por inatividade do Roblox e aos 20 min; se o Idled nao agiu em 10 min sem input, pulsa.
	task.spawn(function()
		while AntiAFK.Enabled and AntiAFK.Token == token do
			task.wait(30)
			if AntiAFK.Enabled and AntiAFK.Token == token and os.clock() - AntiAFK.LastInput > 10 * 60 then
				afkPulse()
				AntiAFK.LastInput = os.clock()
			end
		end
	end)
	return true
end
function AetherUI.GetAntiAFK() return AntiAFK.Enabled end

local AntiKick = { Enabled = false, Installed = false, Blocked = 0, LastNotify = 0, Warned = false }

local function onKickBlocked(kind, reason)
	AntiKick.Blocked = AntiKick.Blocked + 1
	if os.clock() - AntiKick.LastNotify < 3 then return end
	AntiKick.LastNotify = os.clock()
	local text = "Tentativa de " .. kind .. " bloqueada"
	if typeof(reason) == "string" and reason ~= "" then text = text .. ": " .. string.sub(reason, 1, 60) end
	task.defer(function() AetherUI.Notify({ Title = "Anti-Kick", Content = text, Duration = 4 }) end)
end

local function installAntiKick()
	if AntiKick.Installed then return true end
	local player = Players.LocalPlayer
	if not player then return false, "LocalPlayer indisponivel" end
	local hookMeta, getMethod = envFn("hookmetamethod"), envFn("getnamecallmethod")
	if not hookMeta or not getMethod then
		return false, "hookmetamethod/getnamecallmethod nao suportados por este executor"
	end
	local checkCaller = envFn("checkcaller")
	local wrap = envFn("newcclosure") or function(f) return f end

	-- 1) __namecall: player:Kick(...) e game:Shutdown() vindos de scripts do jogo
	local oldNamecall
	local okHook, res = pcall(hookMeta, game, "__namecall", wrap(function(self, ...)
		local method = getMethod()
		if AntiKick.Enabled and typeof(method) == "string" then
			local lower = string.lower(method)
			if (lower == "kick" and self == player) or (lower == "shutdown" and self == game) then
				if not (checkCaller and checkCaller()) then
					onKickBlocked(lower, (...))
					return nil
				end
			end
		end
		return oldNamecall(self, ...)
	end))
	if not okHook then return false, "falha ao hookar __namecall: " .. tostring(res) end
	oldNamecall = res

	-- 2) hookfunction nos metodos (cobre Kick(player) chamado direto, sem namecall). Opcional.
	local hookFn = envFn("hookfunction")
	if hookFn then
		local function hookMethod(instance, methodName, kind)
			pcall(function()
				local original
				original = hookFn(instance[methodName], wrap(function(self, ...)
					if AntiKick.Enabled and self == instance and not (checkCaller and checkCaller()) then
						onKickBlocked(kind, (...))
						return nil
					end
					return original(self, ...)
				end))
			end)
		end
		hookMethod(player, "Kick", "kick")
		hookMethod(game, "Shutdown", "shutdown")
	end

	AntiKick.Installed = true
	return true
end

-- Script recarregado depois de teleportar (reentrada do Anti-Kick e JOIN de servidor).
-- O executor nao guarda o script sozinho: passe a fonte em CreateWindow({ ReloadScript = "..." })
-- ou AetherUI.SetReloadScript("..."). Sem isso, a reentrada ocorre mas o script nao volta sozinho.
local TeleportService = getService("TeleportService")
local GuiService = getService("GuiService")

local Reload = { Script = nil, Queued = false }
-- O AetherBoot.lua deixa aqui o codigo de recarga; ReloadScript/SetReloadScript substituem.
if typeof(getgenv) == "function" then
	pcall(function()
		local code = getgenv().__aetherReload
		if typeof(code) == "string" and code ~= "" then Reload.Script = code end
	end)
end
function AetherUI.SetReloadScript(first, second)
	if first == AetherUI then first = second end
	Reload.Script = (typeof(first) == "string" and first ~= "") and first or nil
	Reload.Queued = false
end

local function queueReload()
	if not Reload.Script or Reload.Queued then return end
	-- Uma fila por servidor, mesmo que a biblioteca tenha sido carregada mais de uma vez.
	local env = nil
	if typeof(getgenv) == "function" then
		local ok, res = pcall(getgenv)
		if ok and typeof(res) == "table" then env = res end
	end
	if env and env.__aetherQueued then return end
	local q = envFn("queue_on_teleport") or envFn("queueonteleport")
	if not q and typeof(syn) == "table" and typeof(syn.queue_on_teleport) == "function" then q = syn.queue_on_teleport end
	if q and pcall(q, Reload.Script) then
		Reload.Queued = true
		if env then env.__aetherQueued = true end
	end
end

-- Qualquer teleporte (inclusive o feito pelo proprio jogo) agenda a recarga.
pcall(function()
	Players.LocalPlayer.OnTeleport:Connect(function(state)
		if state == Enum.TeleportState.Started or state == Enum.TeleportState.InProgress then queueReload() end
	end)
end)

local Hop = { Busy = false, SuppressUntil = 0 }

local function teleportTo(jobId, suppressRejoin)
	queueReload()
	if suppressRejoin then Hop.SuppressUntil = os.clock() + 25 end
	local player = Players.LocalPlayer
	if jobId then
		TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, player)
	else
		TeleportService:Teleport(game.PlaceId, player)
	end
end

local function notify(title, text, duration)
	AetherUI.Notify({ Title = title, Content = text, Duration = duration or 4 })
end

-- Reentrada: quando o cliente e desconectado/kickado (prompt de erro), teleporta de volta ao jogo.
local Rejoin = { Conns = {}, Attempts = {}, Active = false, Token = 0 }

local function triggerRejoin()
	if not AntiKick.Enabled or Rejoin.Active then return end
	if os.clock() < Hop.SuppressUntil then return end -- erro vindo do nosso proprio JOIN
	local now = os.clock()
	local recent = {}
	for _, t in ipairs(Rejoin.Attempts) do
		if now - t < 600 then table.insert(recent, t) end
	end
	Rejoin.Attempts = recent
	if #recent >= 5 then
		task.defer(notify, "Anti-Kick", "Limite de 5 reentradas em 10 min atingido.", 5)
		return
	end
	table.insert(Rejoin.Attempts, now)
	Rejoin.Active = true
	task.spawn(function()
		notify("Anti-Kick", "Desconectado. Reentrando...", 4)
		task.wait(1.5)
		local ok, err = pcall(teleportTo, nil, false)
		if not ok then warn("[AetherUI] Anti-Kick: falha ao reentrar: " .. tostring(err)) end
		task.wait(10)
		Rejoin.Active = false
	end)
end

local function disconnectRejoin()
	Rejoin.Token = Rejoin.Token + 1
	for _, c in ipairs(Rejoin.Conns) do c:Disconnect() end
	Rejoin.Conns = {}
end

local function connectRejoin()
	disconnectRejoin()
	local token = Rejoin.Token
	pcall(function()
		table.insert(Rejoin.Conns, GuiService.ErrorMessageChanged:Connect(function(msg)
			if typeof(msg) ~= "string" or msg == "" then
				local okMsg, current = pcall(function() return GuiService:GetErrorMessage() end)
				msg = okMsg and current or ""
			end
			if msg ~= "" then triggerRejoin() end
		end))
	end)
	task.spawn(function()
		local ok, overlay = pcall(function()
			return getService("CoreGui"):WaitForChild("RobloxPromptGui", 10):WaitForChild("promptOverlay", 10)
		end)
		if ok and overlay and Rejoin.Token == token then
			table.insert(Rejoin.Conns, overlay.ChildAdded:Connect(function(child)
				if child.Name == "ErrorPrompt" then triggerRejoin() end
			end))
		end
	end)
end

-- Retorna ok, nota. ok=false so se nem a reentrada puder ser ativada; nota = aviso sobre o bloqueio local.
function AetherUI.SetAntiKick(first, second)
	if first == AetherUI then first = second end
	local on = first == true
	local note = nil
	if on and not AntiKick.Installed then
		local ok, why = installAntiKick()
		if not ok then note = why end
	end
	AntiKick.Enabled = on -- os hooks ficam instalados; desligado, so repassam a chamada original
	if on then connectRejoin() else disconnectRejoin() end
	return true, note
end
function AetherUI.GetAntiKick() return AntiKick.Enabled end
function AetherUI.GetAntiKickBlocked() return AntiKick.Blocked end

----------------------------------------------------------------
-- Server: JOIN em servidor de menor ping e/ou mais vazio
----------------------------------------------------------------
local function httpGet(url)
	local ok, body = pcall(function() return game:HttpGet(url) end)
	if ok and typeof(body) == "string" and body ~= "" then return body end
	local reqFn = envFn("request") or envFn("http_request")
	if not reqFn and typeof(syn) == "table" and typeof(syn.request) == "function" then reqFn = syn.request end
	if reqFn then
		local ok2, res = pcall(reqFn, { Url = url, Method = "GET" })
		if ok2 and typeof(res) == "table" then
			if res.StatusCode == 429 then return nil, "limite de requisicoes (429)" end
			if typeof(res.Body) == "string" and res.Body ~= "" then return res.Body end
		end
	end
	return nil, "HttpGet/request indisponivel ou falhou"
end

local function fetchServers(order, maxPages)
	local list, cursor = {}, nil
	for _ = 1, maxPages do
		local url = "https://games.roblox.com/v1/games/" .. tostring(game.PlaceId)
			.. "/servers/Public?sortOrder=" .. order .. "&excludeFullGames=true&limit=100"
		if cursor then url = url .. "&cursor=" .. HttpService:UrlEncode(cursor) end
		local body, err
		for attempt = 1, 3 do
			body, err = httpGet(url)
			if body then break end
			task.wait(2 * attempt)
		end
		if not body then
			if #list > 0 then break end
			return nil, err
		end
		local ok, data = pcall(function() return HttpService:JSONDecode(body) end)
		if not ok or typeof(data) ~= "table" or typeof(data.data) ~= "table" then
			if #list > 0 then break end
			return nil, "resposta invalida da API de servidores"
		end
		for _, s in ipairs(data.data) do table.insert(list, s) end
		cursor = data.nextPageCursor
		if typeof(cursor) ~= "string" or cursor == "" then break end
		task.wait(0.35)
	end
	return list
end

local function pingOf(s) return typeof(s.ping) == "number" and s.ping or math.huge end

-- Devolve candidatos em ordem de preferencia. Nunca inclui o servidor atual, lotados ou vazios.
local function rankServers(list, lowPing, empty)
	local pool = {}
	for _, s in ipairs(list) do
		if typeof(s) == "table" and typeof(s.id) == "string" and s.id ~= game.JobId
			and typeof(s.playing) == "number" and typeof(s.maxPlayers) == "number"
			and s.playing >= 1 and s.playing < s.maxPlayers then
			table.insert(pool, s)
		end
	end
	local function byPlayers(a, b)
		if a.playing ~= b.playing then return a.playing < b.playing end
		return pingOf(a) < pingOf(b)
	end
	if empty and not lowPing then
		table.sort(pool, byPlayers) -- so os jogadores contam; ping so desempata
		return pool
	end
	if lowPing and not empty then
		-- nao lotado e nao vazio: prefere >=80% de ocupacao, depois >=50%, >=25% e por fim qualquer um
		local out, used = {}, {}
		for _, minFill in ipairs({ 0.8, 0.5, 0.25, 0 }) do
			local tier = {}
			for _, s in ipairs(pool) do
				if not used[s] and s.playing / s.maxPlayers >= minFill then
					table.insert(tier, s)
					used[s] = true
				end
			end
			table.sort(tier, function(a, b) return pingOf(a) < pingOf(b) end)
			for _, s in ipairs(tier) do table.insert(out, s) end
		end
		return out
	end
	-- os dois: entre o quarto mais vazio dos servidores (minimo 5), o de menor ping
	table.sort(pool, byPlayers)
	local take = math.min(#pool, math.max(5, math.ceil(#pool * 0.25)))
	local top, rest = {}, {}
	for i, s in ipairs(pool) do
		if i <= take then table.insert(top, s) else table.insert(rest, s) end
	end
	table.sort(top, function(a, b)
		if pingOf(a) ~= pingOf(b) then return pingOf(a) < pingOf(b) end
		return a.playing < b.playing
	end)
	for _, s in ipairs(rest) do table.insert(top, s) end
	return top
end

function AetherUI.JoinServer(first, second)
	if first == AetherUI then first = second end
	local opts = typeof(first) == "table" and first or {}
	local lowPing, empty = opts.LowPing == true, opts.Empty == true
	if not lowPing and not empty then return false, "Ative Menor Ping e/ou Vazio" end
	if Hop.Busy then return false, "Ja estou procurando um servidor" end
	if not Players.LocalPlayer then return false, "LocalPlayer indisponivel" end
	Hop.Busy = true
	task.spawn(function()
		notify("Server", "Procurando servidor...", 3)
		local list, err = fetchServers((lowPing and not empty) and "Desc" or "Asc", 5)
		if not list then
			Hop.Busy = false
			notify("Server", "Falha ao listar servidores: " .. tostring(err), 5)
			return
		end
		local candidates = rankServers(list, lowPing, empty)
		if #candidates == 0 then
			Hop.Busy = false
			notify("Server", "Nenhum servidor adequado encontrado.", 5)
			return
		end
		local player = Players.LocalPlayer
		local index, conn = 0, nil
		local function tryNext()
			index = index + 1
			local s = candidates[index]
			if not s or index > 5 then
				if conn then conn:Disconnect(); conn = nil end
				Hop.Busy = false
				notify("Server", "Nao consegui entrar em nenhum servidor.", 5)
				return
			end
			local pingText = typeof(s.ping) == "number" and (", ping " .. tostring(math.floor(s.ping + 0.5)) .. "ms") or ""
			notify("Server", "Entrando: " .. tostring(s.playing) .. "/" .. tostring(s.maxPlayers) .. " jogadores" .. pingText, 4)
			local ok = pcall(teleportTo, s.id, true)
			if not ok then task.defer(tryNext) end
		end
		conn = TeleportService.TeleportInitFailed:Connect(function(p)
			if p == player and Hop.Busy then task.delay(1, tryNext) end
		end)
		tryNext()
		task.delay(60, function()
			if conn then conn:Disconnect(); conn = nil end
			Hop.Busy = false
		end)
	end)
	return true
end

----------------------------------------------------------------
-- Aba Configuracoes (padrao da library, sempre por ultimo)
----------------------------------------------------------------
function Window:_buildSettings()
	local tab = self:_buildTab("Configura\u{E7}\u{F5}es", nil, true)
	tab._isSettings = true
	self._settingsTab = tab

	tab:AddSection({ Name = "Interface" })
	self._sizeSlider = tab:AddSlider({
		Name = "Tamanho da UI", Description = "Ajusta o tamanho da janela; o canto faz o mesmo na m\u{E3}o",
		Min = 50, Max = 200, Default = 100, Suffix = "%", Flag = "Aether_UISize",
		Callback = function(v) self:SetUIScale(v, true) end,
	})
	self._userScale = self._sizeSlider:Get() / 100

	local accentPicker = tab:AddColorPicker({
		Name = "Cor da Interface", Default = Theme.Accent, Flag = "Aether_Accent",
		Callback = function(c) AetherUI.SetAccent(c) end,
	})
	if self._pending and self._pending.Aether_Accent ~= nil then
		AetherUI.SetAccent(accentPicker:Get()) -- aplica ja, sem esperar o callback adiado
	end

	do
		local presets = {
			Color3.fromRGB(214, 44, 42), Color3.fromRGB(232, 120, 28), Color3.fromRGB(214, 170, 24), Color3.fromRGB(46, 160, 68),
			Color3.fromRGB(24, 160, 196), Color3.fromRGB(52, 98, 224), Color3.fromRGB(140, 70, 214), Color3.fromRGB(224, 64, 140),
		}
		local row = newRow(tab, "Frame", "AccentPresets", ROW)
		titleLabel(row, "Temas", 170)
		for i, color in ipairs(presets) do
			local swatch = create("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10 - (#presets - i) * 19, 0.5, 0),
				Size = UDim2.fromOffset(16, 16), BackgroundColor3 = color, Text = "", AutoButtonColor = false, Parent = row,
			})
			stroke(swatch, BLACK, 0, 1.5)
			swatch.MouseButton1Click:Connect(function()
				if dragged() then return end
				accentPicker:Set(color)
			end)
		end
		tab:_index("Botao", "Temas cores prontas", row, "Cor da interface")
	end

	self._rememberState = tab:AddToggle({
		Name = "Lembrar Estado da UI", Description = "Reabre recolhida ou expandida, como voc\u{EA} deixou",
		Default = true, Flag = "Aether_RememberState",
	})

	local notif = tab:AddToggle({
		Name = "Notifica\u{E7}\u{F5}es", Description = "Mostrar cards de notifica\u{E7}\u{E3}o; desligar esconde todas",
		Default = true, Flag = "Aether_Notifications",
		Callback = function(v)
			AetherUI.NotificationsEnabled = v
			if notifyHolder then notifyHolder.Visible = v end
		end,
	})
	AetherUI.NotificationsEnabled = notif:Get()

	self._openOnStart = tab:AddToggle({
		Name = "Abrir ao Iniciar", Description = "Abrir a UI ao iniciar (se n\u{E3}o lembrar o estado)",
		Default = true, Flag = "Aether_OpenOnStart",
	})

	local hud = tab:AddToggle({
		Name = "Aether HUD", Description = "Mostrar o bot\u{E3}o do Aether na HUD do jogo",
		Default = true, Flag = "Aether_HUD",
		Callback = function(v) self:SetHud(v) end,
	})
	self._hud = hud:Get()

	tab:AddSection({ Name = "Prote\u{E7}\u{F5}es" })
	local warned = {}
	local function warnOnce(title, text)
		if warned[title] then return end
		warned[title] = true
		AetherUI.Notify({ Title = title, Content = text, Duration = 5 })
	end
	local function applyAFK(v)
		local ok, why = AetherUI.SetAntiAFK(v)
		if v and not ok then warnOnce("Anti-AFK", "Indispon\u{ED}vel: " .. tostring(why)) end
	end
	local function applyKick(v)
		local ok, note = AetherUI.SetAntiKick(v)
		if v and not ok then
			warnOnce("Anti-Kick", "Indispon\u{ED}vel: " .. tostring(note))
		elseif v and note then
			warnOnce("Anti-Kick", "Bloqueio local indispon\u{ED}vel (" .. tostring(note) .. "); s\u{F3} a reentrada est\u{E1} ativa")
		end
	end
	local afk = tab:AddToggle({
		Name = "Anti-AFK", Description = "Evita o kick por inatividade; n\u{E3}o reentra",
		Default = false, Flag = "Aether_AntiAFK2", Callback = applyAFK,
	})
	applyAFK(afk:Get())
	local antiKick = tab:AddToggle({
		Name = "Anti-Kick", Description = "Bloqueia kick; reentra se for kickado",
		Default = false, Flag = "Aether_AntiKick2", Callback = applyKick,
	})
	applyKick(antiKick:Get())

	tab:AddSection({ Name = "Server" })
	local srvPing = tab:AddToggle({
		Name = "Menor Ping", Description = "Menor ping, sem servidor lotado",
		Default = true, Flag = "Aether_SrvPing",
	})
	local srvEmpty = tab:AddToggle({
		Name = "Vazio", Description = "Menos jogadores, ignora o ping",
		Default = false, Flag = "Aether_SrvEmpty",
	})
	tab:AddButton({
		Name = "Trocar de Servidor", Description = "Com os dois: menor ping e menos jogadores", ButtonText = "JOIN",
		Callback = function()
			local ok, why = AetherUI.JoinServer({ LowPing = srvPing:Get(), Empty = srvEmpty:Get() })
			if not ok then AetherUI.Notify({ Title = "Server", Content = tostring(why), Duration = 4 }) end
		end,
	})

	tab:AddSection({ Name = "Padr\u{F5}es" })
	tab:AddButton({
		Name = "Restaurar Padr\u{F5}es", Description = "Resetar todas as fun\u{E7}\u{F5}es pro padr\u{E3}o", ButtonText = "Resetar",
		Callback = function()
			for _, entry in ipairs(self._savables) do
				if entry.tab ~= tab then
					pcall(function() entry.object:Set(entry.default) end)
				end
			end
			AetherUI.Notify({ Title = self._title, Content = "Fun\u{E7}\u{F5}es restauradas para o padr\u{E3}o.", Duration = 3 })
		end,
	})
	tab:AddButton({
		Name = "Desligar Todos os Toggles", Description = "Desligar todos os toggles ativos nas abas de fun\u{E7}\u{F5}es", ButtonText = "Desligar",
		Callback = function()
			for _, entry in ipairs(self._savables) do
				if entry.tab ~= tab and entry.object.Type == "Toggle" then
					pcall(function() entry.object:Set(false) end)
				end
			end
			AetherUI.Notify({ Title = self._title, Content = "Todos os toggles foram desligados.", Duration = 3 })
		end,
	})
	return tab
end

----------------------------------------------------------------
-- CreateWindow
----------------------------------------------------------------
local function buildWindow(config)
	if typeof(config) == "string" then config = { Name = config } end
	config = normalize(config)

	if typeof(config.ReloadScript) == "string" then AetherUI.SetReloadScript(config.ReloadScript) end

	local self = setmetatable({}, Window)
	self.Flags = {}
	self._name = tostring(config.Name or "AetherHub")
	self._title = tostring(config.Title or "Aether Hub")
	self._savables = {}
	self._userScale = 1
	self._hud = true
	self._tabs = {}
	self._painters = {}
	self._conns = {}
	self._emitQueue = {}
	self._flagCount = {}
	self._state = "Open"
	self._token = 0
	self._onClose = config.OnClose

	local saving = config.ConfigurationSaving
	local savingTable = typeof(saving) == "table" and saving or {}
	self._autosave = saving ~= false and savingTable.Enabled ~= false and config.AutoSave ~= false
	self._configFolder = savingTable.FolderName or config.ConfigFolder or self._name
	self._configFile = savingTable.FileName or config.ConfigFile or "config"

	local registry = guiRegistry()
	local previous = registry and registry[self._name]
	if previous then pcall(function() previous:Destroy() end) end
	local gui = newGui(self._name, 100)
	-- Sem getgenv (LocalScript comum) o nome original ainda identifica a copia anterior.
	if not registry and gui.Parent then
		for _, child in ipairs(gui.Parent:GetChildren()) do
			if child ~= gui and child.Name == self._name and child:IsA("ScreenGui") then child:Destroy() end
		end
	end
	if registry then registry[self._name] = gui end
	self._gui = gui

	local view = self:_view()
	local requested = config.Size
	local panelW, panelH = 290, 262
	if typeof(requested) == "Vector2" then panelW, panelH = requested.X, requested.Y
	elseif typeof(requested) == "UDim2" then panelW, panelH = requested.X.Offset, requested.Y.Offset end
	local compact = view.X < 560
	local tabW = compact and 70 or 80
	local gap = 5
	local m = 4 -- margem para o contorno nao ser cortado pelo CanvasGroup
	local TITLE, SEARCH, SGAP = 34, 24, 6
	panelW = math.max(math.min(panelW, view.X - 2 * (tabW + gap) - 12), 200)
	panelH = math.max(math.min(panelH, view.Y - 24 - SEARCH - SGAP), 190)

	-- root: painel central + colunas de abas fora do painel (esquerda e direita)
	local rootW = panelW + 2 * (tabW + gap) + 2 * m
	local rootH = panelH + SGAP + SEARCH + 2 * m
	self._rootW, self._rootH = rootW, rootH
	local root = create("CanvasGroup", {
		Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(rootW, rootH),
		BackgroundTransparency = 1, GroupTransparency = 1, Parent = gui,
	})
	local scale = create("UIScale", { Scale = 0.94, Parent = root })
	self._win, self._scale = root, scale
	local win = root

	local function makeColumn(x)
		local col = create("ScrollingFrame", {
			Position = UDim2.fromOffset(x, m + TITLE), Size = UDim2.fromOffset(tabW, panelH - TITLE),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0, CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollingDirection = Enum.ScrollingDirection.Y, Parent = root,
		})
		padding(col, 3, 3, 3, 3)
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = col })
		return col
	end
	self._cols = { makeColumn(m), makeColumn(m + tabW + gap + panelW + gap) }

	local panel = create("Frame", {
		Name = "Panel", Position = UDim2.fromOffset(m + tabW + gap, m), Size = UDim2.fromOffset(panelW, panelH),
		BackgroundTransparency = 1, Parent = root,
	})

	-- Barra de titulo vermelha
	local top = create("Frame", {
		Name = "TopBar", Size = UDim2.new(1, 0, 0, TITLE), BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 3, Parent = panel,
	})
	redGradient(top)
	stroke(top, BLACK, 0, 2)
	self._titleLabel = outline(create("TextLabel", {
		Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, -40, 1, 0),
		BackgroundTransparency = 1, Text = self._title, TextColor3 = WHITE, Font = Theme.Display, TextSize = 24,
		TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 4, Parent = top,
	}), 0.1)

	local closeButton = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -5, 0.5, 0), Size = UDim2.fromOffset(26, 24),
		BackgroundColor3 = WHITE, Text = "", AutoButtonColor = false, ZIndex = 5, Parent = top,
	})
	redGradient(closeButton)
	stroke(closeButton, BLACK, 0, 2)
	for _, rot in ipairs({ 45, -45 }) do
		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(15, 3),
			Rotation = rot, BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 6, Parent = closeButton,
		})
	end
	local closeScale = create("UIScale", { Scale = 1, Parent = closeButton })
	closeButton.MouseEnter:Connect(function() tween(closeScale, 0.12, { Scale = 1.08 }) end)
	closeButton.MouseLeave:Connect(function() tween(closeScale, 0.16, { Scale = 1 }) end)
	closeButton.MouseButton1Click:Connect(function() self:Minimize() end)

	-- Corpo escuro semitransparente
	self._content = create("Frame", {
		Name = "Body", Position = UDim2.fromOffset(0, TITLE), Size = UDim2.new(1, 0, 1, -TITLE),
		BackgroundColor3 = Theme.Base, BackgroundTransparency = 0.42, BorderSizePixel = 0,
		ClipsDescendants = true, Parent = panel,
	})
	stroke(self._content, BLACK, 0, 2)

	-- Canto de redimensionar (muda o tamanho da UI)
	local grip = create("TextButton", {
		Name = "Resize", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -3, 1, -3), Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 20, Parent = self._content,
	})
	for i, c in ipairs({ 2.5, 6, 9.5 }) do
		create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(18 - c, 18 - c), Size = UDim2.fromOffset(c * 2.4, 2),
			Rotation = -45, BackgroundColor3 = WHITE, BackgroundTransparency = 0.15, BorderSizePixel = 0, ZIndex = 21, Parent = grip,
		})
	end
	-- A janela cresce a partir do centro. Vetor centro -> grip (sem escala) em pixels de layout:
	-- arrastar d pixels ao longo dessa direcao muda a escala em d / |vetor|, e o canto acompanha o dedo.
	local gripVec = Vector2.new(m + tabW + gap + panelW - 13 - rootW / 2, m + panelH - 13 - rootH / 2)
	local gripLen = math.max(gripVec.Magnitude, 1)
	local gripDir = gripVec / gripLen
	local gripStart, gripScale = nil, 1
	bindDrag(grip, function(input)
		gripStart = Vector2.new(input.Position.X, input.Position.Y)
		gripScale = self._userScale
	end, function(p)
		local d = p - gripStart
		self:SetUIScale((gripScale + d:Dot(gripDir) / gripLen) * 100)
	end)

	-- Barra de busca embaixo
	local searchBar = create("Frame", {
		Name = "SearchBar", Position = UDim2.fromOffset(m + tabW + gap, m + panelH + SGAP), Size = UDim2.fromOffset(panelW, SEARCH),
		BackgroundColor3 = Theme.Base, BackgroundTransparency = 0.42, BorderSizePixel = 0, Parent = root,
	})
	stroke(searchBar, BLACK, 0, 2)
	outline(create("TextLabel", {
		Position = UDim2.fromOffset(10, 0), Size = UDim2.fromOffset(48, SEARCH), BackgroundTransparency = 1, Text = "Buscar",
		TextColor3 = WHITE, Font = Theme.FontBold, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Parent = searchBar,
	}), 0.4)
	local searchFrame = create("Frame", {
		Position = UDim2.fromOffset(60, 3), Size = UDim2.new(1, -66, 1, -6),
		BackgroundColor3 = BLACK, BackgroundTransparency = 0.45, BorderSizePixel = 0, Parent = searchBar,
	})
	local searchStroke = stroke(searchFrame, BLACK, 0.1, 1.5)
	local searchBox = create("TextBox", {
		Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -12, 1, 0), BackgroundTransparency = 1, Text = "",
		PlaceholderText = "Filtrar fun\u{E7}\u{F5}es...", PlaceholderColor3 = Color3.fromRGB(200, 200, 200), TextColor3 = WHITE,
		Font = Theme.FontBold, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, Parent = searchFrame,
	})
	self._searchBox = searchBox
	searchBox.Focused:Connect(function() tween(searchStroke, 0.15, { Color = WHITE, Transparency = 0.2 }) end)
	searchBox.FocusLost:Connect(function() tween(searchStroke, 0.2, { Color = BLACK, Transparency = 0.1 }) end)
	searchBox:GetPropertyChangedSignal("Text"):Connect(function() self:_search(searchBox.Text) end)

	-- Pagina de resultados da busca
	local resultsGroup = create("CanvasGroup", {
		Name = "SearchResults", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
		GroupTransparency = 1, Visible = false, Parent = self._content,
	})
	self._results = create("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		ScrollBarImageColor3 = Theme.Accent, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = resultsGroup,
	})
	padding(self._results, 10, 10, 12, 10)
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = self._results })
	self._resultsPage = { group = resultsGroup, token = 0 }
	table.insert(self._painters, function() self._results.ScrollBarImageColor3 = Theme.Accent end)

	-- Botao HUD / bolinha (janela minimizada). Clique abre/fecha, arrastavel.
	local ball = create("TextButton", {
		Name = "Ball", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(42, 42),
		BackgroundColor3 = WHITE, AutoButtonColor = false, Text = "", Visible = false, Parent = gui,
	})
	redGradient(ball)
	create("UICorner", { CornerRadius = UDim.new(0, 9), Parent = ball })
	stroke(ball, BLACK, 0, 2)
	self._ballLabel = outline(create("TextLabel", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = string.upper(string.sub(self._title, 1, 1)),
		TextColor3 = WHITE, Font = Theme.Display, TextSize = 24, Parent = ball,
	}), 0.1)
	self._ball = ball
	self._ballScale = create("UIScale", { Scale = 0, Parent = ball })
	self._ballPos = UDim2.fromOffset(34, math.floor(view.Y * 0.32))
	ball.Position = self._ballPos

	local ballStart, ballOrigin, ballMoved = nil, nil, false
	bindDrag(ball, function(input)
		ballStart = Vector2.new(input.Position.X, input.Position.Y)
		ballOrigin = ball.Position
		ballMoved = false
	end, function(p)
		local delta = p - ballStart
		if delta.Magnitude > 6 then ballMoved = true end
		if not ballMoved then return end
		local viewSize = self:_view()
		local r = 24
		local nx = math.clamp(ballOrigin.X.Offset + delta.X, r, math.max(viewSize.X - r, r))
		local ny = math.clamp(ballOrigin.Y.Offset + delta.Y, r, math.max(viewSize.Y - r, r))
		ball.Position = UDim2.fromOffset(nx, ny)
		self._ballPos = ball.Position
	end, function()
		if not ballMoved then self:Toggle() end
	end)

	-- Arrastar a janela pela barra superior
	local dragStart, dragOrigin = nil, nil
	bindDrag(top, function(input)
		dragStart = Vector2.new(input.Position.X, input.Position.Y)
		dragOrigin = win.Position
	end, function(p)
		local delta = p - dragStart
		local target = UDim2.new(dragOrigin.X.Scale, dragOrigin.X.Offset + delta.X, dragOrigin.Y.Scale, dragOrigin.Y.Offset + delta.Y)
		win.Position = clampCenter(target, win.AbsoluteSize, self:_view(), 0)
	end)

	-- Tecla opcional para minimizar/restaurar
	if typeof(config.ToggleKey) == "EnumItem" then
		table.insert(self._conns, UserInputService.InputBegan:Connect(function(input, processed)
			if processed then return end
			if input.KeyCode == config.ToggleKey then self:Toggle() end
		end))
	end

	table.insert(Windows, self)

	-- Restaura valores salvos (aplicados quando cada elemento e criado)
	if self._autosave then
		local data = self:_readFile(self._configFile)
		if data then
			self._pending = typeof(data.Flags) == "table" and data.Flags or data
		end
	end

	-- Aba Configuracoes (sempre a ultima)
	local okSettings, settingsErr = pcall(function() self:_buildSettings() end)
	if not okSettings then warn("[AetherUI] falha ao criar a aba Configuracoes: " .. tostring(settingsErr)) end

	-- Escala salva pode nao caber nesta tela: limita (sem disparar autosave).
	self._loading = true
	self:SetUIScale(self._userScale * 100)
	self._loading = false
	scale.Scale = 0.94 * self._userScale

	-- Estado recolhido/expandido entra no arquivo de configuracao como flag interna.
	self.Flags["Aether_Minimized"] = {
		Type = "State",
		Get = function() return self._state == "Minimized" end,
		Set = function() end, -- so e lido na inicializacao; carregar um perfil nao recolhe a janela
	}

	if self._autosave then task.delay(1, function() if not self._destroyed then self:_dirty() end end) end

	-- Animacao de abertura
	local startMinimized = false
	local savedMin = self._pending and self._pending.Aether_Minimized
	if self._rememberState and self._rememberState:Get() and typeof(savedMin) == "boolean" then
		startMinimized = savedMin
	elseif self._openOnStart and not self._openOnStart:Get() then
		startMinimized = true
	end
	if startMinimized then
		self._state = "Minimized"
		root.Visible = false
		ball.Visible = true
		self._ballScale.Scale = 1
	else
		tween(win, 0.26, { GroupTransparency = 0 })
		tween(scale, 0.3, { Scale = self._userScale })
		if self._hud then
			ball.Visible = true
			tween(self._ballScale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
		end
	end
	return self
end

function AetherUI.CreateWindow(first, second)
	local config = first
	if first == AetherUI then config = second end -- aceita AetherUI:CreateWindow(...)
	local ok, result = xpcall(buildWindow, function(err)
		return debug.traceback(tostring(err), 2)
	end, config)
	if not ok then
		warn("[AetherUI] Falha ao criar a janela:\n" .. tostring(result))
		error(result, 0)
	end
	return result
end

----------------------------------------------------------------
-- Compatibilidade com a API antiga (recursos removidos viram no-op seguro,
-- para scripts antigos continuarem carregando)
----------------------------------------------------------------
local startClock = os.clock()

local function dummyObject()
	return setmetatable({}, { __index = function() return function() return nil end end })
end

local dummyTab = setmetatable({}, {
	__index = function(_, key)
		if typeof(key) == "string" and (key:sub(1, 3) == "Add" or key:sub(1, 6) == "Create") then
			return function() return dummyObject() end
		end
		return function() return nil end
	end,
})

-- Abas Menu/Settings foram removidas: devolve uma aba "fantasma" que ignora tudo.
function Window:GetMenuTab() return dummyTab end
function Window:GetSettingsTab() return self._settingsTab or dummyTab end

function Window:SetCompact(value) self._compact = value == true end
function Window:GetCompact() return self._compact == true end
function Window:SetSidebarCollapsed() end
function Window:GetSidebarCollapsed() return false end
function Window:ToggleSidebar() end

local perfState = { Low = false, Smart = false, SmartConfig = {} }
local function lastArg(first, second)
	if first == AetherUI then return second end
	return first
end
function AetherUI.SetLowPerformance(first, second) perfState.Low = lastArg(first, second) == true end
function AetherUI.GetLowPerformance() return perfState.Low end
function AetherUI.SetSmartPerformance(first, second) perfState.Smart = lastArg(first, second) == true end
function AetherUI.GetSmartPerformance() return perfState.Smart end
function AetherUI.SetSmartPerformanceConfig(first, second)
	local cfg = lastArg(first, second)
	if typeof(cfg) == "table" then perfState.SmartConfig = cfg end
end
function AetherUI.GetSmartPerformanceConfig() return perfState.SmartConfig end
function AetherUI.GetSmartPerformanceStats() return {} end
function AetherUI.GetPing()
	local ok, value = pcall(function()
		return getService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	return ok and tonumber(value) or 0
end
function AetherUI.GetUptime() return os.clock() - startClock end
function AetherUI.GetPerformanceStats()
	return { FPS = 0, Ping = AetherUI.GetPing(), Uptime = AetherUI.GetUptime() }
end

function Window:SetLowPerformance(v) AetherUI.SetLowPerformance(v) end
function Window:GetLowPerformance() return perfState.Low end
function Window:SetSmartPerformance(v) AetherUI.SetSmartPerformance(v) end
function Window:GetSmartPerformance() return perfState.Smart end
function Window:ToggleSmartPerformance() perfState.Smart = not perfState.Smart end
function Window:SetSmartPerformanceConfig(c) AetherUI.SetSmartPerformanceConfig(c) end
function Window:GetSmartPerformanceConfig() return perfState.SmartConfig end
function Window:GetSmartPerformanceStats() return {} end
function Window:GetPerformanceStats() return AetherUI.GetPerformanceStats() end

-- Icones vetoriais por nome foram removidos (abas aceitam rbxassetid).
AetherUI.Icons = {}
function AetherUI.RegisterIcon() return nil end
function AetherUI.CreateIcon() return nil end
function AetherUI.GetIcons() return {} end

AetherUI.Window = Window
return AetherUI

--[=[
	EXEMPLO

	local AetherUI = loadstring(game:HttpGet("SUA_URL"))()  -- ou require(modulo)

	local window = AetherUI.CreateWindow({
		Name = "MeuScript",              -- nome do ScreenGui e pasta de configuracao
		Title = "Aether Hub",
		Size = Vector2.new(250, 330),    -- tamanho do painel central (opcional)
		-- ToggleKey = Enum.KeyCode.RightShift,
	})

	local main = window:AddTab("Principal")
	main:AddSection("Jogador")
	main:AddToggle({ Name = "Velocidade", Default = false, Callback = function(on) print("speed", on) end })
	main:AddSlider({ Name = "Valor", Min = 16, Max = 120, Default = 16, Suffix = " sps", Callback = print })
	main:AddDropdown({ Name = "Alvo", Options = { "Cabeca", "Peito" }, Default = "Cabeca", Callback = print })
	main:AddMultiDropdown({ Name = "Itens", Options = { "A", "B", "C" }, Callback = print })
	main:AddRadioGroup({ Name = "Modo", Options = { "Leve", "Normal", "Forte" }, Default = "Normal", Callback = print })
	main:AddColorPicker({ Name = "Cor", Default = Color3.fromRGB(255, 0, 0), Callback = print })
	main:AddButton({ Name = "Avisar", Callback = function()
		AetherUI.Notify({ Title = "Ok", Content = "Funcionando", Duration = 3 })
	end })

	-- Os elementos de valor sao salvos sozinhos e restaurados na proxima execucao.
	-- Para controlar a chave salva use Flag = "NomeUnico" no elemento.
]=]
