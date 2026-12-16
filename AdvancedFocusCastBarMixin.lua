---@type string, AdvancedFocusCastBar
local addonName, Private = ...
local LibEditMode = LibStub("LibEditMode")
local LibSharedMedia = LibStub("LibSharedMedia-3.0")

local RejectsUntaggedSecrets = select(4, GetBuildInfo()) >= 120200

-- 64x64; row k has its first k texels lit, so the sampled row sets the dash length per 64-texel period
local GlowDashTexture = "Interface\\AddOns\\" .. addonName .. "\\Media\\PixelGlowDash.tga"

local castTimeFormatter = C_StringUtil.CreateNumericRuleFormatter()
castTimeFormatter:SetBreakpoints({
	{
		threshold = 0,
		step = 0.1,
		format = "%.1f",
	},
	{
		threshold = 10,
		step = 1,
		format = "%d",
	},
	{
		threshold = 30,
		step = 1,
		format = ">30",
	},
})

---@class AdvancedFocusCastBarMixin
AdvancedFocusCastBarMixin = {}

function AdvancedFocusCastBarMixin:OnLoad()
	self:Hide()

	self.events = {
		-- start or update events
		"UNIT_SPELLCAST_START",
		"UNIT_SPELLCAST_DELAYED",
		"UNIT_SPELLCAST_CHANNEL_START",
		"UNIT_SPELLCAST_CHANNEL_UPDATE",
		"UNIT_SPELLCAST_EMPOWER_START",
		"UNIT_SPELLCAST_EMPOWER_UPDATE",
		-- end or failed events
		"UNIT_SPELLCAST_STOP",
		"UNIT_SPELLCAST_FAILED",
		"UNIT_SPELLCAST_INTERRUPTED",
		"UNIT_SPELLCAST_CHANNEL_STOP",
		"UNIT_SPELLCAST_EMPOWER_STOP",
		-- meta events
		"UNIT_SPELLCAST_INTERRUPTIBLE",
		"UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
	}

	-- color caching
	self.colors = {
		Uninterruptible = CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorUninterruptible),
		InterruptibleCanInterrupt = CreateColorFromHexString(
			AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCanInterrupt
		),
		InterruptibleCannotInterrupt = CreateColorFromHexString(
			AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCannotInterrupt
		),
		InterruptTick = CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorInterruptTick),
	}

	-- initial layouting
	do
		self.CastBar.InterruptBar.Tick = self.CastBar.InterruptBar:CreateTexture()

		PixelUtil.SetRoundLayoutToNearestPixelRecursively(self, true)

		self.CastBar.InterruptBar.Tick:SetColorTexture(
			self.colors.InterruptTick.r,
			self.colors.InterruptTick.g,
			self.colors.InterruptTick.b
		)

		self.CastBar.InterruptBar.Tick:SetSize(2, AdvancedFocusCastBarSaved.Settings.Height)
		self:AdjustDirection(false)
		self.CastBar.InterruptBar.Tick:AddMaskTexture(self.CastBar.Mask)

		if RejectsUntaggedSecrets then
			-- todo: remove this fully after 12.2
			self.CastBar.InterruptBar:Hide()
		end

		self.CastBar:SetStatusBarTexture(AdvancedFocusCastBarSaved.Settings.Texture)

		self.InterruptCooldown.Cooldown:SetCountdownMillisecondsThreshold(3)
		-- action buttons gate countdown numbers behind the countdownForCooldowns CVar; this element is pointless without them
		self.InterruptCooldown.Cooldown:SetHideCountdownNumbers(false)
		self.InterruptCooldown.Cooldown:SetScript("OnCooldownDone", function()
			self.InterruptCooldown.DesaturatedIcon:SetAlpha(0)
		end)

		self:SetSize(AdvancedFocusCastBarSaved.Settings.Width, AdvancedFocusCastBarSaved.Settings.Height)
		self:AdjustIconLayout()
		self:AdjustSpellNameTextWidth()

		do
			local texture = self.CastBar:GetStatusBarTexture()
			if texture then
				texture:SetDrawLayer("BORDER")
			end
			self.castBarTexture = texture
		end

		for _, side in ipairs({ "Top", "Right", "Bottom", "Left" }) do
			self.Glow[side]:SetTexture(GlowDashTexture, "REPEAT", "CLAMP", "NEAREST")
		end

		self.Glow:SetScript("OnShow", function(glow)
			glow.Animation:Play()
		end)
		self.Glow:SetScript("OnHide", function(glow)
			glow.Animation:Stop()
		end)

		self.Ticker:SetScript("OnLoop", function()
			self:OnTick()
		end)

		self.Border:SetBackdrop({
			edgeFile = "Interface\\Buttons\\WHITE8x8",
			edgeSize = 1,
		})
		self.Border:SetBackdropBorderColor(0.1, 0.1, 0.1, 1)
		self.Border:SetShown(AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowBorder])
		self:SetFontAndFontSize()
		self:ToggleTargetNameVisibility()
		self:AdjustCustomTextsPosition()
		self:AdjustBackgroundOpacity()

		if RejectsUntaggedSecrets then
			-- todo: also revisit this
			self.CustomElementsFrame.TargetMarker = self.CustomElementsFrame.TargetMarkerText
		end

		self:AdjustTargetMarkerScale()
	end

	-- edit mode setup
	do
		self.firstFrameTimestamp = 0

		LibEditMode:RegisterCallback("enter", GenerateClosure(self.OnEditModeEnter, self))
		LibEditMode:RegisterCallback("exit", GenerateClosure(self.OnEditModeExit, self))
		LibEditMode:RegisterCallback("layout", GenerateClosure(self.RestoreEditModePosition, self))

		Private.EventRegistry:RegisterCallback(
			Private.Enum.Events.EDIT_MODE_POSITION_CHANGED,
			self.OnEvent,
			self,
			Private.Enum.Events.EDIT_MODE_POSITION_CHANGED
		)

		local defaults = Private.Settings.GetDefaultSettings()

		LibEditMode:AddFrame(self, GenerateClosure(self.OnEditModePositionChange, self), {
			point = defaults.Point,
			x = defaults.OffsetX,
			y = defaults.OffsetY,
		}, Private.L.EditMode.AddonName)

		---@param key Setting
		---@return SliderSettings
		local function GetSliderSettingsForOption(key)
			if key == Private.Enum.Setting.SecondaryFontScale then
				return {
					min = 0.1,
					max = 5,
					step = 0.01,
				}
			end

			if key == Private.Enum.Setting.TargetMarkerScale then
				return {
					min = 0,
					max = 10,
					step = 0.01,
				}
			end

			if key == Private.Enum.Setting.TickWidth then
				return {
					min = 0,
					max = 16,
					step = 1,
				}
			end

			if key == Private.Enum.Setting.FontSize then
				return {
					min = 8,
					max = 32,
					step = 1,
				}
			end

			if key == Private.Enum.Setting.Opacity then
				return {
					min = 0.2,
					max = 1,
					step = 0.01,
				}
			end

			if key == Private.Enum.Setting.OutOfRangeOpacity then
				return {
					min = 0.2,
					max = 1,
					step = 0.01,
				}
			end

			if key == Private.Enum.Setting.BackgroundOpacity then
				return {
					min = 0,
					max = 1,
					step = 0.01,
				}
			end

			if key == Private.Enum.Setting.Width then
				return {
					min = 10,
					max = 2000,
					step = 1,
				}
			end

			if key == Private.Enum.Setting.Height then
				return {
					min = 10,
					max = 1000,
					step = 1,
				}
			end

			if key == Private.Enum.Setting.OffsetX then
				local width = GetPhysicalScreenSize()

				return {
					min = -(width / 2),
					max = (width / 2),
					step = 1,
				}
			end

			if key == Private.Enum.Setting.OffsetY then
				local width, height = GetPhysicalScreenSize()

				return {
					min = -(height / 2),
					max = height / 2,
					step = 1,
				}
			end

			error(
				string.format(
					"Slider Settings for key '%s' are either not implemented or you're calling this with the wrong key.",
					key
				)
			)
		end

		---@param key Setting
		---@return LibEditModeSetting
		local function CreateSetting(key)
			local L = Private.L.Settings

			if key == Private.Enum.Setting.SecondaryFontScale then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.SecondaryFontScale
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					value = math.floor(value * 100) / 100
					if value ~= AdvancedFocusCastBarSaved.Settings.SecondaryFontScale then
						AdvancedFocusCastBarSaved.Settings.SecondaryFontScale = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.SecondaryFontScaleLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.SecondaryFontScale,
					desc = L.SecondaryFontScaleTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.TargetMarkerScale then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.TargetMarkerScale
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					value = math.floor(value * 100) / 100
					if value ~= AdvancedFocusCastBarSaved.Settings.TargetMarkerScale then
						AdvancedFocusCastBarSaved.Settings.TargetMarkerScale = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.TargetMarkerScaleLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.TargetMarkerScale,
					desc = L.TargetMarkerScaleTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.Opacity then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.Opacity
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					value = math.floor(value * 100) / 100
					if value ~= AdvancedFocusCastBarSaved.Settings.Opacity then
						AdvancedFocusCastBarSaved.Settings.Opacity = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.OpacityLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.Opacity,
					desc = L.OpacityTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
					formatter = FormatPercentage,
				}
			end

			if key == Private.Enum.Setting.OutOfRangeOpacity then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.OutOfRangeOpacity
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					value = math.floor(value * 100) / 100
					if value ~= AdvancedFocusCastBarSaved.Settings.OutOfRangeOpacity then
						AdvancedFocusCastBarSaved.Settings.OutOfRangeOpacity = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.OutOfRangeOpacityLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.OutOfRangeOpacity,
					desc = L.OutOfRangeOpacityTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
					formatter = FormatPercentage,
				}
			end

			if key == Private.Enum.Setting.BackgroundOpacity then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.BackgroundOpacity
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					value = math.floor(value * 100) / 100
					if value ~= AdvancedFocusCastBarSaved.Settings.BackgroundOpacity then
						AdvancedFocusCastBarSaved.Settings.BackgroundOpacity = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.BackgroundOpacityLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.BackgroundOpacity,
					desc = L.BackgroundOpacityTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
					formatter = FormatPercentage,
				}
			end

			if key == Private.Enum.Setting.TickWidth then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.TickWidth
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.TickWidth then
						AdvancedFocusCastBarSaved.Settings.TickWidth = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.TickWidthLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.TickWidth,
					desc = L.TickWidthTooltip,
					hidden = RejectsUntaggedSecrets,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.FontSize then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.FontSize
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.FontSize then
						AdvancedFocusCastBarSaved.Settings.FontSize = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.FontSizeLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.FontSize,
					desc = L.FontSizeTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.Font then
				---@param layoutName string
				---@param value string
				local function Set(layoutName, value)
					if AdvancedFocusCastBarSaved.Settings.Font ~= value then
						AdvancedFocusCastBarSaved.Settings.Font = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@param path string
				---@param label string
				---@return string globalName
				local function CreateAndGetFontIfNeeded(path, label)
					local sanitizedName = string.gsub(label, " ", "")
					local globalName = addonName .. "_" .. sanitizedName

					if _G[globalName] == nil then
						local locale = GAME_LOCALE or GetLocale()
						local overrideAlphabet = "roman"
						if locale == "koKR" then
							overrideAlphabet = "korean"
						elseif locale == "zhCN" then
							overrideAlphabet = "simplifiedchinese"
						elseif locale == "zhTW" then
							overrideAlphabet = "traditionalchinese"
						elseif locale == "ruRU" then
							overrideAlphabet = "russian"
						end

						---@type CreateFontFamilyMemberInfo[]
						local members = {}
						local coreFont = GameFontNormal
						local alphabets = { "roman", "korean", "simplifiedchinese", "traditionalchinese", "russian" }
						for _, alphabet in ipairs(alphabets) do
							local forAlphabet = coreFont:GetFontObjectForAlphabet(alphabet)
							local file, size, _ = forAlphabet:GetFont()
							if alphabet == overrideAlphabet then
								table.insert(members, {
									alphabet = alphabet,
									file = path,
									height = size,
									flags = "",
								})
							else
								table.insert(members, {
									alphabet = alphabet,
									file = file,
									height = size,
									flags = "",
								})
							end
						end

						local font = CreateFontFamily(globalName, members)
						font:SetTextColor(1, 1, 1)
						_G[globalName] = font
					end

					return globalName
				end

				local function Generator(owner, rootDescription, data)
					local fonts = CopyTable(LibSharedMedia:List(LibSharedMedia.MediaType.FONT))
					table.sort(fonts)
					local byLabel = LibSharedMedia:HashTable(LibSharedMedia.MediaType.FONT)

					for index, label in pairs(fonts) do
						local path = byLabel[label]

						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.Font == path
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), path)
						end

						local radio = rootDescription:CreateRadio(label, IsEnabled, SetProxy)

						radio:AddInitializer(function(button, elementDescription, menu)
							local globalName = CreateAndGetFontIfNeeded(path, label)
							button.fontString:SetFontObject(globalName)
						end)
					end

					rootDescription:SetScrollMode(30 * 20)
				end

				---@type LibEditModeDropdown
				return {
					name = L.FontLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.FontTooltip,
					default = defaults.Font,
					multiple = false,
					generator = Generator,
					set = Set,
				}
			end

			if key == Private.Enum.Setting.Point then
				---@param layoutName string
				---@param value string
				local function Set(layoutName, value)
					AdvancedFocusCastBarSaved.Settings.Point = value

					Private.EventRegistry:TriggerEvent(Private.Enum.Events.EDIT_MODE_POSITION_CHANGED)
				end

				local function Generator(owner, rootDescription, data)
					for pointKey, value in pairs(Private.Enum.Point) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.Point == value
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), value)
						end

						rootDescription:CreateRadio(value, IsEnabled, SetProxy)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.PointLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.PointTooltip,
					default = defaults.Point,
					multiple = false,
					generator = Generator,
					set = Set,
				}
			end

			if key == Private.Enum.Setting.CustomTextsPosition then
				---@param layoutName string
				---@param value string
				local function Set(layoutName, value)
					AdvancedFocusCastBarSaved.Settings.CustomTextsPosition = value

					Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
				end

				local function Generator(owner, rootDescription, data)
					for customTextsPositionKey, value in pairs(Private.Enum.CustomTextsPosition) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.CustomTextsPosition == value
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), value)
						end

						rootDescription:CreateRadio(L.CustomTextPositionLabels[value], IsEnabled, SetProxy)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.CustomTextPositionLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.CustomTextPositionTooltip,
					default = defaults.CustomTextsPosition,
					multiple = false,
					generator = Generator,
					set = Set,
					disabled = not AdvancedFocusCastBarSaved.Settings.FeatureFlags
						[Private.Enum.FeatureFlag.ShowTargetName]
						and not AdvancedFocusCastBarSaved.Settings.FeatureFlags
						[Private.Enum.FeatureFlag.ShowInterruptSource],
				}
			end

			if key == Private.Enum.Setting.Unit then
				---@param layoutName string
				---@param value string
				local function Set(layoutName, value)
					AdvancedFocusCastBarSaved.Settings.Unit = value

					Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
				end

				local function Generator(owner, rootDescription, data)
					for unitKey, value in pairs(Private.Enum.Unit) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.Unit == value
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), value)
						end

						rootDescription:CreateRadio(L.UnitLabels[value], IsEnabled, SetProxy)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.UnitLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.UnitTooltip,
					default = defaults.Unit,
					multiple = false,
					generator = Generator,
					set = Set,
				}
			end

			if key == Private.Enum.Setting.Texture then
				---@param layoutName string
				---@param value string
				local function Set(layoutName, value)
					if AdvancedFocusCastBarSaved.Settings.Texture ~= value then
						AdvancedFocusCastBarSaved.Settings.Texture = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				local function Generator(owner, rootDescription, data)
					local textures = CopyTable(LibSharedMedia:List(LibSharedMedia.MediaType.STATUSBAR))
					table.sort(textures)
					local byLabel = LibSharedMedia:HashTable(LibSharedMedia.MediaType.STATUSBAR)

					for index, label in pairs(textures) do
						local path = byLabel[label]

						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.Texture == path
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), path)
						end

						rootDescription:CreateRadio(
							string.format("|T%s:%d:%d|t %s", path, 19, 19, label),
							IsEnabled,
							SetProxy
						)
					end

					rootDescription:SetScrollMode(30 * 20)
				end

				---@type LibEditModeDropdown
				return {
					name = L.TextureLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.TextureTooltip,
					default = defaults.Texture,
					multiple = false,
					generator = Generator,
					set = Set,
				}
			end

			if key == Private.Enum.Setting.CustomSound then
				---@param layoutName string
				---@param value number|string
				local function Set(layoutName, value)
					if AdvancedFocusCastBarSaved.Settings.CustomSound ~= value then
						AdvancedFocusCastBarSaved.Settings.CustomSound = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
						self:PlayCustomSound()
					end
				end

				local function Generator(owner, rootDescription, data)
					local sounds = CopyTable(LibSharedMedia:List(LibSharedMedia.MediaType.SOUND))
					table.sort(sounds)

					for index, label in pairs(sounds) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.CustomSound == label
						end

						local function SetProxy()
							Set(LibEditMode:GetActiveLayoutName(), label)
						end

						rootDescription:CreateRadio(label, IsEnabled, SetProxy)
					end

					rootDescription:SetScrollMode(30 * 20)
				end

				---@type LibEditModeDropdown
				return {
					name = L.CustomSoundLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					desc = L.CustomSoundTooltip,
					default = defaults.CustomSound,
					multiple = false,
					generator = Generator,
					set = Set,
				}
			end

			if key == Private.Enum.Setting.ColorUninterruptible then
				---@param layoutName string
				---@param value ColorMixin
				local function Set(layoutName, value)
					local color = value:GenerateHexColor()

					if AdvancedFocusCastBarSaved.Settings.ColorUninterruptible ~= color then
						AdvancedFocusCastBarSaved.Settings.ColorUninterruptible = color
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, color)
					end
				end

				---@return colorRGBA
				local function Get()
					return CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorUninterruptible)
				end

				---@type LibEditModeColorPicker
				return {
					name = L.ColorUninterruptibleLabel,
					desc = L.ColorUninterruptibleTooltip,
					default = CreateColorFromHexString(defaults.ColorUninterruptible),
					set = Set,
					get = Get,
					kind = LibEditMode.SettingType.ColorPicker,
				}
			end

			if key == Private.Enum.Setting.ColorInterruptibleCanInterrupt then
				---@param layoutName string
				---@param value ColorMixin
				local function Set(layoutName, value)
					local color = value:GenerateHexColor()

					if AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCanInterrupt ~= color then
						AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCanInterrupt = color
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, color)
					end
				end

				---@return colorRGBA
				local function Get()
					return CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCanInterrupt)
				end

				---@type LibEditModeColorPicker
				return {
					name = L.ColorInterruptibleCanInterruptLabel,
					desc = L.ColorInterruptibleCanInterruptTooltip,
					default = CreateColorFromHexString(defaults.ColorInterruptibleCanInterrupt),
					set = Set,
					get = Get,
					kind = LibEditMode.SettingType.ColorPicker,
				}
			end

			if key == Private.Enum.Setting.ColorInterruptibleCannotInterrupt then
				---@param layoutName string
				---@param value ColorMixin
				local function Set(layoutName, value)
					local color = value:GenerateHexColor()

					if AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCannotInterrupt ~= color then
						AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCannotInterrupt = color
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, color)
					end
				end

				---@return colorRGBA
				local function Get()
					return CreateColorFromHexString(
						AdvancedFocusCastBarSaved.Settings.ColorInterruptibleCannotInterrupt
					)
				end

				---@type LibEditModeColorPicker
				return {
					name = L.ColorInterruptibleCannotInterruptLabel,
					desc = L.ColorInterruptibleCannotInterruptTooltip,
					default = CreateColorFromHexString(defaults.ColorInterruptibleCannotInterrupt),
					set = Set,
					get = Get,
					kind = LibEditMode.SettingType.ColorPicker,
				}
			end

			if key == Private.Enum.Setting.ColorGlow then
				---@param layoutName string
				---@param value ColorMixin
				local function Set(layoutName, value)
					local color = value:GenerateHexColor()

					if AdvancedFocusCastBarSaved.Settings.ColorGlow ~= color then
						AdvancedFocusCastBarSaved.Settings.ColorGlow = color
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, color)
					end
				end

				---@return colorRGBA
				local function Get()
					return CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorGlow)
				end

				---@type LibEditModeColorPicker
				return {
					name = L.ColorGlowLabel,
					desc = L.ColorGlowTooltip,
					default = CreateColorFromHexString(defaults.ColorGlow),
					set = Set,
					get = Get,
					kind = LibEditMode.SettingType.ColorPicker,
				}
			end

			if key == Private.Enum.Setting.ColorInterruptTick then
				---@param layoutName string
				---@param value ColorMixin
				local function Set(layoutName, value)
					local color = value:GenerateHexColor()

					if AdvancedFocusCastBarSaved.Settings.ColorInterruptTick ~= color then
						AdvancedFocusCastBarSaved.Settings.ColorInterruptTick = color
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, color)
					end
				end

				---@return colorRGBA
				local function Get()
					return CreateColorFromHexString(AdvancedFocusCastBarSaved.Settings.ColorInterruptTick)
				end

				---@type LibEditModeColorPicker
				return {
					name = L.ColorInterruptTickLabel,
					desc = L.ColorInterruptTickTooltip,
					default = CreateColorFromHexString(defaults.ColorInterruptTick),
					hidden = RejectsUntaggedSecrets,
					set = Set,
					get = Get,
					kind = LibEditMode.SettingType.ColorPicker,
				}
			end

			if key == Private.Enum.Setting.LoadConditionContentType then
				local function Generator(owner, rootDescription, data)
					for label, id in pairs(Private.Enum.ContentType) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[id]
						end

						local function Toggle()
							AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[id] =
								not AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[id]

							Private.EventRegistry:TriggerEvent(
								Private.Enum.Events.SETTING_CHANGED,
								key,
								AdvancedFocusCastBarSaved.Settings.LoadConditionContentType
							)
						end

						local translated = L.LoadConditionContentTypeLabels[id]
						rootDescription:CreateCheckbox(translated, IsEnabled, Toggle, {
							value = label,
							multiple = true,
						})
					end
				end

				---@param layoutName string
				---@param values table<FeatureFlag, boolean>
				local function Set(layoutName, values)
					local hasChanges = false

					for id, bool in pairs(values) do
						if AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[id] ~= bool then
							AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[id] = bool
							hasChanges = true
						end
					end

					if hasChanges then
						Private.EventRegistry:TriggerEvent(
							Private.Enum.Events.SETTING_CHANGED,
							key,
							AdvancedFocusCastBarSaved.Settings.LoadConditionContentType
						)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.LoadConditionContentTypeLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					default = defaults.LoadConditionContentType,
					desc = L.LoadConditionContentTypeTooltip,
					generator = Generator,
					-- technically is a reset only
					set = Set,
				}
			end

			if key == Private.Enum.Setting.FeatureFlag then
				local function Generator(owner, rootDescription, data)
					local order = {
						Private.Enum.FeatureFlag.ShowIcon,
						Private.Enum.FeatureFlag.ShowCastTime,
						Private.Enum.FeatureFlag.ShowBorder,
						Private.Enum.FeatureFlag.ShowImportantSpellsGlow,
						Private.Enum.FeatureFlag.ShowTargetMarker,
						Private.Enum.FeatureFlag.ShowTargetName,
						Private.Enum.FeatureFlag.UseTargetClassColor,
						Private.Enum.FeatureFlag.ShowInterruptSource,
						Private.Enum.FeatureFlag.UseInterruptSourceClassColor,
						Private.Enum.FeatureFlag.PlayTTSOnCastStart,
						Private.Enum.FeatureFlag.PlayTargetingTTSReminder,
						Private.Enum.FeatureFlag.UnfillChannels,
						Private.Enum.FeatureFlag.IgnoreFriendlies,
						Private.Enum.FeatureFlag.HideWhenUninterruptible,
					}

					if RejectsUntaggedSecrets then
						table.insert(order, 2, Private.Enum.FeatureFlag.ShowInterruptCooldown)
					end

					for index, id in ipairs(order) do
						local title = L.FeatureFlagSettingTitles[id]

						if title then
							if index > 0 then
								rootDescription:CreateDivider()
							end

							rootDescription:CreateTitle(title)
						end

						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.FeatureFlags[id]
						end

						local function Toggle()
							AdvancedFocusCastBarSaved.Settings.FeatureFlags[id] =
								not AdvancedFocusCastBarSaved.Settings.FeatureFlags[id]

							Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, { id })

							if
								id == Private.Enum.FeatureFlag.ShowInterruptSource
								or id == Private.Enum.FeatureFlag.ShowTargetName
							then
								local thisState = AdvancedFocusCastBarSaved.Settings.FeatureFlags[id]

								local otherId = id == Private.Enum.FeatureFlag.ShowInterruptSource
									and Private.Enum.FeatureFlag.ShowTargetName
									or Private.Enum.FeatureFlag.ShowInterruptSource
								local otherState = AdvancedFocusCastBarSaved.Settings.FeatureFlags[otherId]

								if not thisState and not otherState then
									LibEditMode:DisableFrameSetting(self, L.CustomTextPositionLabel)
								else
									LibEditMode:EnableFrameSetting(self, L.CustomTextPositionLabel)
								end
							end
						end

						local translated = L.FeatureFlagLabels[id]
						rootDescription:CreateCheckbox(translated, IsEnabled, Toggle, {
							value = id,
							multiple = true,
						})
					end
				end

				---@param layoutName string
				---@param values table<string, boolean>
				local function Set(layoutName, values)
					local hasChanges = false
					local changedIds = {}

					for id, bool in pairs(values) do
						if AdvancedFocusCastBarSaved.Settings.FeatureFlags[id] ~= bool then
							AdvancedFocusCastBarSaved.Settings.FeatureFlags[id] = bool
							hasChanges = true
							table.insert(changedIds, id)
						end
					end

					if hasChanges then
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, changedIds)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.FeatureFlagLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					default = defaults.FeatureFlags,
					desc = L.FeatureFlagTooltip,
					generator = Generator,
					-- technically is a reset only
					set = Set,
				}
			end

			if key == Private.Enum.Setting.LoadConditionRole then
				local function Generator(owner, rootDescription, data)
					for label, id in pairs(Private.Enum.Role) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.LoadConditionRole[id] == true
						end

						local function Toggle()
							AdvancedFocusCastBarSaved.Settings.LoadConditionRole[id] =
								not AdvancedFocusCastBarSaved.Settings.LoadConditionRole[id]

							Private.EventRegistry:TriggerEvent(
								Private.Enum.Events.SETTING_CHANGED,
								key,
								AdvancedFocusCastBarSaved.Settings.LoadConditionRole
							)
						end

						local translated = L.LoadConditionRoleLabels[id]

						rootDescription:CreateCheckbox(translated, IsEnabled, Toggle, {
							value = label,
							multiple = true,
						})
					end
				end

				---@param layoutName string
				---@param values table<string, boolean>
				local function Set(layoutName, values)
					local hasChanges = false

					for id, bool in pairs(values) do
						if AdvancedFocusCastBarSaved.Settings.LoadConditionRole[id] ~= bool then
							AdvancedFocusCastBarSaved.Settings.LoadConditionRole[id] = bool
							hasChanges = true
						end
					end

					if hasChanges then
						Private.EventRegistry:TriggerEvent(
							Private.Enum.Events.SETTING_CHANGED,
							key,
							AdvancedFocusCastBarSaved.Settings.LoadConditionRole
						)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.LoadConditionRoleLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					default = defaults.LoadConditionRole,
					desc = L.LoadConditionRoleTooltip,
					generator = Generator,
					-- technically is a reset only
					set = Set,
				}
			end

			if key == Private.Enum.Setting.FontFlags then
				local function Generator(owner, rootDescription, data)
					for label, id in pairs(Private.Enum.FontFlags) do
						local function IsEnabled()
							return AdvancedFocusCastBarSaved.Settings.FontFlags[id] == true
						end

						local function Toggle()
							AdvancedFocusCastBarSaved.Settings.FontFlags[id] =
								not AdvancedFocusCastBarSaved.Settings.FontFlags[id]

							Private.EventRegistry:TriggerEvent(
								Private.Enum.Events.SETTING_CHANGED,
								key,
								AdvancedFocusCastBarSaved.Settings.FontFlags
							)
						end

						local translated = L.FontFlagsLabels[id]

						rootDescription:CreateCheckbox(translated, IsEnabled, Toggle, {
							value = label,
							multiple = true,
						})
					end
				end

				---@param layoutName string
				---@param values table<string, boolean>
				local function Set(layoutName, values)
					local hasChanges = false

					for id, bool in pairs(values) do
						if AdvancedFocusCastBarSaved.Settings.FontFlags[id] ~= bool then
							AdvancedFocusCastBarSaved.Settings.FontFlags[id] = bool
							hasChanges = true
						end
					end

					if hasChanges then
						Private.EventRegistry:TriggerEvent(
							Private.Enum.Events.SETTING_CHANGED,
							key,
							AdvancedFocusCastBarSaved.Settings.FontFlags
						)

						LibEditMode:RefreshFrameSettings(self)
					end
				end

				---@type LibEditModeDropdown
				return {
					name = L.FontFlagsLabel,
					kind = Enum.EditModeSettingDisplayType.Dropdown,
					default = defaults.FontFlags,
					desc = L.FontFlagsTooltip,
					generator = Generator,
					-- technically is a reset only
					set = Set,
				}
			end

			if key == Private.Enum.Setting.Width then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.Width
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.Width then
						AdvancedFocusCastBarSaved.Settings.Width = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.FrameWidthLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.Width,
					desc = L.FrameWidthTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.Height then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.Height
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.Height then
						AdvancedFocusCastBarSaved.Settings.Height = value
						Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, key, value)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.FrameHeightLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.Height,
					desc = L.FrameHeightTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.OffsetX then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.OffsetX
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.OffsetX then
						AdvancedFocusCastBarSaved.Settings.OffsetX = value

						Private.EventRegistry:TriggerEvent(Private.Enum.Events.EDIT_MODE_POSITION_CHANGED)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.OffsetXLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.OffsetX,
					desc = L.OffsetXTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			if key == Private.Enum.Setting.OffsetY then
				local sliderSettings = GetSliderSettingsForOption(key)

				---@param layoutName string
				---@return number
				local function Get(layoutName)
					return AdvancedFocusCastBarSaved.Settings.OffsetY
				end

				---@param layoutName string
				---@param value number
				local function Set(layoutName, value)
					if value ~= AdvancedFocusCastBarSaved.Settings.OffsetY then
						AdvancedFocusCastBarSaved.Settings.OffsetY = value

						Private.EventRegistry:TriggerEvent(Private.Enum.Events.EDIT_MODE_POSITION_CHANGED)
					end
				end

				---@type LibEditModeSlider
				return {
					name = L.OffsetYLabel,
					kind = Enum.EditModeSettingDisplayType.Slider,
					default = defaults.OffsetY,
					desc = L.OffsetYTooltip,
					get = Get,
					set = Set,
					minValue = sliderSettings.min,
					maxValue = sliderSettings.max,
					valueStep = sliderSettings.step,
				}
			end

			error(
				string.format(
					"Edit Mode Settings for key '%s' are either not implemented or you're calling this with the wrong key.",
					key or "NO KEY"
				)
			)
		end

		LibEditMode:AddFrameSettings(self, {
			CreateSetting(Private.Enum.Setting.Width),
			CreateSetting(Private.Enum.Setting.Height),
			CreateSetting(Private.Enum.Setting.LoadConditionContentType),
			CreateSetting(Private.Enum.Setting.LoadConditionRole),
			CreateSetting(Private.Enum.Setting.Texture),
			CreateSetting(Private.Enum.Setting.FeatureFlag),
			CreateSetting(Private.Enum.Setting.Opacity),
			CreateSetting(Private.Enum.Setting.OutOfRangeOpacity),
			CreateSetting(Private.Enum.Setting.BackgroundOpacity),
			CreateSetting(Private.Enum.Setting.Font),
			CreateSetting(Private.Enum.Setting.FontSize),
			CreateSetting(Private.Enum.Setting.FontFlags),
			CreateSetting(Private.Enum.Setting.SecondaryFontScale),
			CreateSetting(Private.Enum.Setting.TargetMarkerScale),
			CreateSetting(Private.Enum.Setting.ColorUninterruptible),
			CreateSetting(Private.Enum.Setting.ColorInterruptibleCanInterrupt),
			CreateSetting(Private.Enum.Setting.ColorInterruptibleCannotInterrupt),
			CreateSetting(Private.Enum.Setting.ColorInterruptTick),
			CreateSetting(Private.Enum.Setting.ColorGlow),
			CreateSetting(Private.Enum.Setting.TickWidth),
			CreateSetting(Private.Enum.Setting.CustomTextsPosition),
			CreateSetting(Private.Enum.Setting.Point),
			CreateSetting(Private.Enum.Setting.OffsetX),
			CreateSetting(Private.Enum.Setting.OffsetY),
			CreateSetting(Private.Enum.Setting.Unit),
			CreateSetting(Private.Enum.Setting.CustomSound),
		})

		---@param title string
		---@param text string
		---@param button1 string
		---@return table
		local function CreateReadOnlyPopup(title, text, button1)
			return {
				id = addonName,
				whileDead = true,
				text = title,
				button1 = button1,
				hasEditBox = true,
				hasWideEditBox = true,
				editBoxWidth = 350,
				hideOnEscape = true,
				OnShow = function(popupSelf)
					local editBox = popupSelf:GetEditBox()
					editBox:SetText(text)
					editBox:HighlightText()

					local ctrlDown = false

					editBox:SetScript("OnKeyDown", function(_, key)
						if key == "LCTRL" or key == "RCTRL" or key == "LMETA" or key == "RMETA" then
							ctrlDown = true
						end
					end)
					editBox:SetScript("OnKeyUp", function(_, key)
						C_Timer.After(0.2, function()
							ctrlDown = false
						end)

						if ctrlDown and (key == "C" or key == "X") then
							StaticPopup_Hide(addonName)
						end
					end)
				end,
				EditBoxOnEscapePressed = function(popupSelf)
					popupSelf:GetParent():Hide()
				end,
				EditBoxOnTextChanged = function(popupSelf)
					-- ctrl + x sets the text to "" but this triggers hiding and shouldn't trigger resetting the text
					local currentText = popupSelf:GetText()

					if currentText == "" or currentText == text then
						return
					end

					popupSelf:SetText(text)
				end,
			}
		end

		---@param title string
		---@param button1 string
		---@param initialText string
		---@param OnAccept fun(text: string)
		---@return table
		local function CreateWritablePopup(title, button1, initialText, OnAccept)
			local dialogInfo = {
				id = addonName,
				whileDead = true,
				text = title,
				button1 = button1,
				button2 = CLOSE,
				hasEditBox = true,
				hasWideEditBox = true,
				editBoxWidth = 350,
				hideOnEscape = true,
				editBoxText = initialText,
				OnAccept = function(popupSelf)
					local editBox = popupSelf:GetEditBox()

					OnAccept(strtrim(editBox:GetText()))
				end,
			}

			if initialText ~= "" then
				dialogInfo.OnShow = function(popupSelf)
					local editBox = popupSelf:GetEditBox()
					editBox:SetText(initialText)
				end
			end

			return dialogInfo
		end

		local function OnImportButtonClick()
			StaticPopupDialogs[addonName] = CreateWritablePopup(
				Private.L.Settings.Import,
				Private.L.Settings.Import,
				"",
				function(importString)
					local success, hasAnyChange = Private.Settings.Import(importString)

					if hasAnyChange and LibEditMode:IsInEditMode() then
						LibEditMode:RefreshFrameSettings(self)
					end
				end
			)

			StaticPopup_Hide(addonName)
			StaticPopup_Show(addonName)
		end

		local function OnExportButtonClick()
			StaticPopupDialogs[addonName] =
				CreateReadOnlyPopup(Private.L.Settings.Export, Private.Settings.Export(), ACCEPT)

			StaticPopup_Hide(addonName)
			StaticPopup_Show(addonName)
		end

		local function OnDiscordLinkClick()
			local link = C_EncodingUtil.DeserializeCBOR(
				C_EncodingUtil.DecodeBase64("oURsaW5rWB1odHRwczovL2Rpc2NvcmQuZ2cvQzVTVGpZUnNDRA==")
			).link

			StaticPopupDialogs[addonName] = CreateReadOnlyPopup("Discord", link, ACCEPT)

			StaticPopup_Hide(addonName)
			StaticPopup_Show(addonName)
		end

		local function OnCustomTTSOnCastStartTextClick()
			StaticPopupDialogs[addonName] = CreateWritablePopup(
				Private.L.Settings.CustomizeTTSOnCastStartButtonText,
				ACCEPT,
				AdvancedFocusCastBarSaved.Settings.CustomTTSOnCastStartText or Private.L.Settings.CastStartText,
				function(newText)
					if newText ~= AdvancedFocusCastBarSaved.Settings.CustomTTSOnCastStartText then
						AdvancedFocusCastBarSaved.Settings.CustomTTSOnCastStartText = newText
					end
				end
			)

			StaticPopup_Hide(addonName)
			StaticPopup_Show(addonName)
		end

		LibEditMode:AddFrameSettingsButtons(self, {
			{
				click = OnCustomTTSOnCastStartTextClick,
				text = Private.L.Settings.CustomizeTTSOnCastStartButtonText,
			},
			{
				click = OnImportButtonClick,
				text = Private.L.Settings.Import,
			},
			{
				click = OnExportButtonClick,
				text = Private.L.Settings.Export,
			},
			{
				click = OnDiscordLinkClick,
				text = "Discord",
			},
		})

		-- dummy cast text is already AdvancedFocusCastBar and the selection label layering
		-- makes it impossible to see some of the options changing in real time
		self.Selection.Label:HookScript("OnShow", function(labelSelf)
			labelSelf:Hide()
		end)
	end

	Private.EventRegistry:RegisterCallback(Private.Enum.Events.SETTING_CHANGED, self.OnSettingsChange, self)

	FrameUtil.RegisterFrameForEvents(self, {
		"ZONE_CHANGED_NEW_AREA",
		"LOADING_SCREEN_DISABLED",
		"UPDATE_INSTANCE_INFO",
		"FIRST_FRAME_RENDERED",
	})

	self:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")

	do
		local playerClass = select(3, UnitClass("player"))

		if playerClass == Constants.UICharacterClasses.Warlock then
			self:RegisterUnitEvent("UNIT_PET", "player")
		end
	end

	self:ToggleTargetMarkerIntegration()
	self:ToggleInterruptCooldownIntegration()
	self:ToggleUnitIntegration()
	self:SetFrameStrata("HIGH")
	self:LayoutGlow()
end

function AdvancedFocusCastBarMixin:ToggleUnitIntegration()
	FrameUtil.UnregisterFrameForEvents(self, self.events)
	FrameUtil.RegisterFrameForUnitEvents(self, self.events, AdvancedFocusCastBarSaved.Settings.Unit)

	if AdvancedFocusCastBarSaved.Settings.Unit == Private.Enum.Unit.Focus then
		self:UnregisterEvent("PLAYER_TARGET_CHANGED")
		self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	else
		self:UnregisterEvent("PLAYER_FOCUS_CHANGED")
		self:RegisterEvent("PLAYER_TARGET_CHANGED")
	end
end

function AdvancedFocusCastBarMixin:AdjustSpellNameTextWidth()
	local iconSize = AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowIcon]
		and AdvancedFocusCastBarSaved.Settings.Height
		or 0
	local interruptCooldownSize = self:ShouldShowInterruptCooldown() and AdvancedFocusCastBarSaved.Settings.Height or 0
	local castTimeSize = AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowCastTime]
		and 2 * AdvancedFocusCastBarSaved.Settings.Height
		or 0
	local maxWidth = AdvancedFocusCastBarSaved.Settings.Width - 4 - iconSize - interruptCooldownSize - castTimeSize

	self.CastBar.SpellNameText:SetWidth(maxWidth)
end

function AdvancedFocusCastBarMixin:AdjustDirection(isChannel)
	local unfill = isChannel and AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.UnfillChannels]
	local mode = unfill and 2 or isChannel and 1 or 0

	-- runs on every cast start, but the layout only differs between casts, channels and unfilling channels
	if mode == self.directionMode then
		return
	end

	self.directionMode = mode

	self.CastBar.InterruptBar:ClearAllPoints()
	self.CastBar.InterruptBar.Tick:ClearAllPoints()

	if unfill then
		self.CastBar:SetReverseFill(false)
		self.CastBar.Positioner:SetReverseFill(false)
		self.CastBar.InterruptBar:SetReverseFill(true)

		self.CastBar.InterruptBar:SetPoint("RIGHT", self.CastBar.Positioner:GetStatusBarTexture(), "RIGHT")
		self.CastBar.InterruptBar.Tick:SetPoint("RIGHT", self.CastBar.InterruptBar:GetStatusBarTexture(), "LEFT")
	else
		self.CastBar:SetReverseFill(isChannel)
		self.CastBar.Positioner:SetReverseFill(isChannel)
		self.CastBar.InterruptBar:SetReverseFill(isChannel)

		if isChannel then
			self.CastBar.InterruptBar:SetPoint("RIGHT", self.CastBar.Positioner:GetStatusBarTexture(), "LEFT")
			self.CastBar.InterruptBar.Tick:SetPoint("RIGHT", self.CastBar.InterruptBar:GetStatusBarTexture(), "LEFT")
		else
			self.CastBar.InterruptBar:SetPoint("LEFT", self.CastBar.Positioner:GetStatusBarTexture(), "RIGHT")
			self.CastBar.InterruptBar.Tick:SetPoint("LEFT", self.CastBar.InterruptBar:GetStatusBarTexture(), "RIGHT")
		end
	end
end

function AdvancedFocusCastBarMixin:IsPastLoadingScreen()
	return self.firstFrameTimestamp > 0 and (GetTime() - self.firstFrameTimestamp) > 1
end

function AdvancedFocusCastBarMixin:ToggleTargetMarkerIntegration()
	if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetMarker] then
		self:RegisterEvent("RAID_TARGET_UPDATE")
	else
		self:UnregisterEvent("RAID_TARGET_UPDATE")
	end
end

function AdvancedFocusCastBarMixin:UpdateTargetMarker()
	if not AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetMarker] then
		self.CustomElementsFrame.TargetMarker:Hide()
		return
	end

	-- RAID_TARGET_UPDATE only fires when a marker is (un)assigned, not when the
	-- watched unit itself changes. Re-query the live marker so a focus/target
	-- swap between casts can't leave a stale icon from the previous unit.
	local index = GetRaidTargetIndex(AdvancedFocusCastBarSaved.Settings.Unit)

	if index == nil then
		self.CustomElementsFrame.TargetMarker:Hide()
	else
		self:SetTargetMarkerIcon(index)
		self.CustomElementsFrame.TargetMarker:Show()
	end
end

function AdvancedFocusCastBarMixin:SetTargetMarkerIcon(index)
	if RejectsUntaggedSecrets then
		-- revisit this once SetRaidTargetIconTexture doesn't throw anymore
		self.CustomElementsFrame.TargetMarker:SetText(
			C_ChatInfo.ReplaceIconAndGroupExpressions(string.format("{rt%d}", index), false, true)
		)
	else
		SetRaidTargetIconTexture(self.CustomElementsFrame.TargetMarker, index)
	end
end

function AdvancedFocusCastBarMixin:AdjustTargetMarkerScale()
	-- 16 is the base size the TargetMarker texture is defined at in the XML
	-- template, so a scale of 1 renders it at its default dimensions
	local size = 16 * AdvancedFocusCastBarSaved.Settings.TargetMarkerScale

	if RejectsUntaggedSecrets then
		local font, _, flags = self.CustomElementsFrame.TargetMarker:GetFont()
		self.CustomElementsFrame.TargetMarker:SetFont(font, size, flags)
	else
		self.CustomElementsFrame.TargetMarker:SetSize(size, size)
	end
end

function AdvancedFocusCastBarMixin:PlayCustomSound()
	local path = LibSharedMedia:Fetch(LibSharedMedia.MediaType.SOUND, AdvancedFocusCastBarSaved.Settings.CustomSound,
		true)

	if path then
		PlaySoundFile(path, "Master")
	end
end

function AdvancedFocusCastBarMixin:MaybePlayCastStartTTS()
	if
		AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.PlayTTSOnCastStart]
		and self.contentType ~= Private.Enum.ContentType.Raid
	then
		-- a selected custom sound takes priority over the text-to-speech text
		local customSound = AdvancedFocusCastBarSaved.Settings.CustomSound

		if customSound ~= -1 then
			self:PlayCustomSound()
			return
		end

		local text = AdvancedFocusCastBarSaved.Settings.CustomTTSOnCastStartText or Private.L.Settings.CastStartText
		self:PlayTTS(text)
	end
end

function AdvancedFocusCastBarMixin:AdjustIconLayout()
	local height = AdvancedFocusCastBarSaved.Settings.Height
	local showIcon = AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowIcon]
	local showInterruptCooldown = self:ShouldShowInterruptCooldown()

	self.Icon:SetSize(height, height)
	self.InterruptCooldown:SetSize(height, height)
	self.Icon:SetShown(showIcon)
	self.InterruptCooldown:SetShown(showInterruptCooldown)

	self.CastBar:ClearAllPoints()

	if showIcon then
		self.CastBar:SetPoint("TOPLEFT", self.Icon, "TOPRIGHT", 0, 0)
	else
		self.CastBar:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
	end

	if showInterruptCooldown then
		self.CastBar:SetPoint("BOTTOMRIGHT", self.InterruptCooldown, "BOTTOMLEFT", 0, 0)
	else
		self.CastBar:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, 0)
	end

	local adjustedWidth = AdvancedFocusCastBarSaved.Settings.Width
		- (showIcon and height or 0)
		- (showInterruptCooldown and height or 0)

	self.CastBar:SetSize(adjustedWidth, height)
	self.CastBar.Mask:SetSize(adjustedWidth, height)
	self.CastBar.Positioner:SetSize(adjustedWidth, height)
	self.CastBar.InterruptBar:SetSize(adjustedWidth, height)
	self.CastBar.InterruptBar.Tick:SetSize(AdvancedFocusCastBarSaved.Settings.TickWidth, height)
end

function AdvancedFocusCastBarMixin:ShouldShowInterruptCooldown()
	return RejectsUntaggedSecrets
		and self.interruptId ~= nil
		and AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowInterruptCooldown] == true
end

-- cooldown events fire on every GCD in combat, so they are only listened to while the bar is shown
function AdvancedFocusCastBarMixin:ToggleInterruptCooldownIntegration()
	if
		RejectsUntaggedSecrets
		and self:IsShown()
		and AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowInterruptCooldown]
	then
		self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
		self:RegisterEvent("PET_BAR_UPDATE_COOLDOWN")
	else
		self:UnregisterEvent("SPELL_UPDATE_COOLDOWN")
		self:UnregisterEvent("PET_BAR_UPDATE_COOLDOWN")
	end
end

function AdvancedFocusCastBarMixin:UpdateInterruptCooldown()
	if not self:ShouldShowInterruptCooldown() then
		return
	end

	-- ignoreGCD: on-GCD interrupts like Avenger's Shield would otherwise swipe after every other cast while ready
	local duration = C_Spell.GetSpellCooldownDuration(self.interruptId, true)

	if duration == nil then
		self.InterruptCooldown.Cooldown:Clear()
		self.InterruptCooldown.DesaturatedIcon:SetAlpha(0)
	else
		self.InterruptCooldown.Cooldown:SetCooldownFromDurationObject(duration)
		self.InterruptCooldown.DesaturatedIcon:SetAlphaFromBoolean(duration:IsZero(), 0, 1)
	end
end

do
	---@param spellID number?
	---@param interruptId number
	---@return boolean
	local function IsOtherSpell(spellID, interruptId)
		return spellID ~= nil and not issecretvalue(spellID) and spellID ~= interruptId
	end

	function AdvancedFocusCastBarMixin:OnSpellUpdateCooldown(event, spellID, baseSpellID)
		-- the edit mode preview drives its own cooldown
		if self.demoInterval ~= nil then
			return
		end

		-- a nil spellID asks for a full refresh; anything else names the changed spell like
		-- CooldownViewerItemMixin:NeedsCooldownUpdate expects. Pet cooldown events have no payload.
		if
			IsOtherSpell(spellID, self.interruptId)
			and (baseSpellID == nil or IsOtherSpell(baseSpellID, self.interruptId))
		then
			return
		end

		self:UpdateInterruptCooldown()
	end
end

function AdvancedFocusCastBarMixin:OnShow()
	self.Ticker:Play()
	self:ToggleInterruptCooldownIntegration()

	-- cooldown events are ignored while hidden, so catch up here
	if self.demoInterval == nil then
		self:UpdateInterruptCooldown()
	end
end

function AdvancedFocusCastBarMixin:OnHide()
	self.Ticker:Stop()
	self:ToggleInterruptCooldownIntegration()
end

function AdvancedFocusCastBarMixin:OnSettingsChange(key, value)
	if key == Private.Enum.Setting.Width then
		self:SetWidth(value)
		self:AdjustIconLayout()
		self:AdjustSpellNameTextWidth()
		self:RefreshGlow()
	elseif key == Private.Enum.Setting.Height then
		self:SetHeight(value)
		self:AdjustIconLayout()
		self:AdjustSpellNameTextWidth()
		self:RefreshGlow()
	elseif key == Private.Enum.Setting.Opacity then
		self:SetAlpha(value)
	elseif key == Private.Enum.Setting.Texture then
		self.CastBar:SetStatusBarTexture(value)
		self.castBarTexture = self.CastBar:GetStatusBarTexture()
	elseif
		key == Private.Enum.Setting.Font
		or key == Private.Enum.Setting.FontSize
		or key == Private.Enum.Setting.FontFlags
		or key == Private.Enum.Setting.SecondaryFontScale
	then
		self:SetFontAndFontSize()
	elseif key == Private.Enum.Setting.TargetMarkerScale then
		self:AdjustTargetMarkerScale()
	elseif key == Private.Enum.Setting.ColorUninterruptible then
		self.colors.Uninterruptible = CreateColorFromHexString(value)
	elseif key == Private.Enum.Setting.ColorInterruptibleCanInterrupt then
		self.colors.InterruptibleCanInterrupt = CreateColorFromHexString(value)
	elseif key == Private.Enum.Setting.ColorInterruptibleCannotInterrupt then
		self.colors.InterruptibleCannotInterrupt = CreateColorFromHexString(value)
	elseif key == Private.Enum.Setting.ColorGlow then
		self:RefreshGlow()
	elseif key == Private.Enum.Setting.ColorInterruptTick then
		self.colors.InterruptTick = CreateColorFromHexString(value)
	elseif key == Private.Enum.Setting.BackgroundOpacity then
		self:AdjustBackgroundOpacity()
	elseif key == Private.Enum.Setting.TickWidth then
		self.CastBar.InterruptBar.Tick:SetShown(value > 0)
		self.CastBar.InterruptBar.Tick:SetWidth(value)
	elseif key == Private.Enum.Setting.OutOfRangeOpacity then
		if value == 1 then
			self:SetAlpha(1)
		end
	elseif key == Private.Enum.Setting.CustomTextsPosition then
		self:AdjustCustomTextsPosition()
	elseif key == Private.Enum.Setting.Unit then
		self:ToggleUnitIntegration()
	elseif key == Private.Enum.Setting.FeatureFlag then
		for index, id in ipairs(value) do
			if id == Private.Enum.FeatureFlag.ShowIcon then
				self:AdjustIconLayout()
				self:AdjustSpellNameTextWidth()
			elseif id == Private.Enum.FeatureFlag.ShowInterruptCooldown then
				self:ToggleInterruptCooldownIntegration()
				self:AdjustIconLayout()
				self:AdjustSpellNameTextWidth()
				self:UpdateInterruptCooldown()
			elseif id == Private.Enum.FeatureFlag.ShowCastTime then
				self.CastBar.CastTimeText:SetShown(AdvancedFocusCastBarSaved.Settings.FeatureFlags[id])
				self:AdjustSpellNameTextWidth()
			elseif id == Private.Enum.FeatureFlag.ShowBorder then
				self.Border:SetShown(AdvancedFocusCastBarSaved.Settings.FeatureFlags[id])
				self:RefreshGlow()
			elseif id == Private.Enum.FeatureFlag.ShowImportantSpellsGlow then
				if not AdvancedFocusCastBarSaved.Settings.FeatureFlags[id] then
					self:HideGlow()
				end
			elseif id == Private.Enum.FeatureFlag.ShowTargetMarker then
				self.CustomElementsFrame.TargetMarker:SetShown(AdvancedFocusCastBarSaved.Settings.FeatureFlags[id])
				self:ToggleTargetMarkerIntegration()
			elseif id == Private.Enum.FeatureFlag.ShowTargetName then
				self:ToggleTargetNameVisibility()
			elseif id == Private.Enum.FeatureFlag.HideWhenUninterruptible then
				if AdvancedFocusCastBarSaved.Settings.FeatureFlags[id] and self.interruptId == nil then
					for _, event in next, self.events do
						self:UnregisterEvent(event)
					end
				else
					self:ToggleUnitIntegration()
				end
			end
		end
	end
end

function AdvancedFocusCastBarMixin:AdjustCustomTextsPosition()
	local point = AdvancedFocusCastBarSaved.Settings.CustomTextsPosition

	local factor = (
			point == Private.Enum.CustomTextsPosition.TOPLEFT or point == Private.Enum.CustomTextsPosition.TOPRIGHT
		)
		and 1
		or -1

	self.CustomElementsFrame.TargetNameText:ClearAllPoints()
	self.CustomElementsFrame.TargetNameText:SetPoint(point, self, point, 0, 8 * factor)
end

function AdvancedFocusCastBarMixin:ToggleTargetNameVisibility()
	self:SetTargetNameVisibility(
		AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetName]
	)
end

function AdvancedFocusCastBarMixin:AdjustBackgroundOpacity()
	self.CastBar.Background:SetAlpha(AdvancedFocusCastBarSaved.Settings.BackgroundOpacity)
end

function AdvancedFocusCastBarMixin:SetTargetNameVisibility(bool)
	self.CustomElementsFrame.TargetNameText:SetShown(bool)
end

function AdvancedFocusCastBarMixin:SetFontAndFontSize()
	local otherSize = AdvancedFocusCastBarSaved.Settings.SecondaryFontScale
		* AdvancedFocusCastBarSaved.Settings.FontSize

	local countdownText = self.InterruptCooldown.Cooldown:GetCountdownFontString()

	local fontStrings = {
		[self.CastBar.CastTimeText] = AdvancedFocusCastBarSaved.Settings.FontSize,
		[self.CastBar.SpellNameText] = AdvancedFocusCastBarSaved.Settings.FontSize,
		-- slightly smaller so sub-3s values don't clip
		[countdownText] = AdvancedFocusCastBarSaved.Settings.FontSize * 0.85,
		[self.CustomElementsFrame.TargetNameText] = otherSize,
		[self.CustomElementsFrame.InterruptSourceText] = otherSize,
	}

	local targetYOffset = otherSize * 0.66 * -1

	local flags = AdvancedFocusCastBarSaved.Settings.FontFlags[Private.Enum.FontFlags.OUTLINE] and "OUTLINE" or ""

	for fontString, targetFontSize in pairs(fontStrings) do
		local ok = pcall(function()
			fontString:SetFont(AdvancedFocusCastBarSaved.Settings.Font, targetFontSize, flags)
		end)

		if not ok then
			fontString:SetFont("Fonts\\FRIZQT__.TTF", targetFontSize, flags)
			print(
				string.format(
					"AdvancedFocusCastBar: The font '%s' is invalid. Falling back to the default font.",
					AdvancedFocusCastBarSaved.Settings.Font
				)
			)
			AdvancedFocusCastBarSaved.Settings.Font = "Fonts\\FRIZQT__.TTF"
		end

		if AdvancedFocusCastBarSaved.Settings.FontFlags[Private.Enum.FontFlags.SHADOW] then
			fontString:SetShadowOffset(1, -1)
			fontString:SetShadowColor(0, 0, 0, 1)
		else
			fontString:SetShadowOffset(0, 0)
		end

		if
			fontString ~= self.CastBar.CastTimeText
			and fontString ~= self.CastBar.SpellNameText
			and fontString ~= countdownText
		then
			fontString:ClearAllPoints()
			fontString:SetPoint(AdvancedFocusCastBarSaved.Settings.CustomTextsPosition, 0, targetYOffset)
		end
	end
end

function AdvancedFocusCastBarMixin:RestoreEditModePosition()
	self:ClearAllPoints()
	self:SetPoint(
	---@diagnostic disable-next-line: param-type-mismatch
		AdvancedFocusCastBarSaved.Settings.Point,
		AdvancedFocusCastBarSaved.Settings.OffsetX,
		AdvancedFocusCastBarSaved.Settings.OffsetY
	)
end

function AdvancedFocusCastBarMixin:OnEditModePositionChange(frame, layoutName, point, x, y)
	x = math.floor(x)
	y = math.floor(y)

	AdvancedFocusCastBarSaved.Settings.Point = point
	AdvancedFocusCastBarSaved.Settings.OffsetX = x
	AdvancedFocusCastBarSaved.Settings.OffsetY = y

	Private.EventRegistry:TriggerEvent(Private.Enum.Events.EDIT_MODE_POSITION_CHANGED)
end

do
	local PreviewIconDataProvider = nil

	function AdvancedFocusCastBarMixin:GetRandomIcon()
		if PreviewIconDataProvider == nil then
			PreviewIconDataProvider =
				CreateAndInitFromMixin(IconDataProviderMixin, IconDataProviderExtraType.Spellbook, true)
		end

		return PreviewIconDataProvider:GetRandomIcon()
	end
end

function AdvancedFocusCastBarMixin:LoopPreview()
	if not self:IsPastLoadingScreen() then
		return
	end

	local dummyDuration = C_DurationUtil.CreateDuration()
	dummyDuration:SetTimeFromStart(GetTime(), 3)

	self.castInformation = {
		duration = dummyDuration,
		isChannel = math.random(0, 1) == 1,
		name = addonName,
		notInterruptible = math.random(0, 1) == 1,
		texture = self:GetRandomIcon(),
		isImportant = math.random(0, 1) == 1,
	}

	self:ProcessCastInformation()
	self:Show()
end

-- /run AdvancedFocusCastBarParent:ToggleDemo()
function AdvancedFocusCastBarMixin:ToggleDemo()
	if self.demoInterval == nil then
		self:OnEditModeEnter()
	else
		self:OnEditModeExit()
	end
end

function AdvancedFocusCastBarMixin:OnEditModeEnter()
	if not self:IsPastLoadingScreen() then
		return
	end

	if self.demoInterval ~= nil then
		self.demoInterval:Cancel()
		self.demoInterval = nil
	end

	self.demoInterval = C_Timer.NewTicker(3, GenerateClosure(self.LoopPreview, self))
	self:LoopPreview()
	self:SetScript("OnEvent", nil)
end

function AdvancedFocusCastBarMixin:OnEditModeExit()
	if self.demoInterval ~= nil then
		self.demoInterval:Cancel()
		self.demoInterval = nil
	end

	self:SetScript("OnEvent", self.OnEvent)
	self:Hide()
end

function AdvancedFocusCastBarMixin:GetOpacityWithRangeCheck(theOpacity)
	if AdvancedFocusCastBarSaved.Settings.OutOfRangeOpacity < 1 then
		local inRange = C_Spell.IsSpellInRange(self.interruptId, AdvancedFocusCastBarSaved.Settings.Unit)

		if inRange ~= nil then
			theOpacity = inRange == true and theOpacity or AdvancedFocusCastBarSaved.Settings.OutOfRangeOpacity
		end
	end

	return theOpacity
end

function AdvancedFocusCastBarMixin:SetAlphaFromFeatureFlag(interruptDuration, opacity)
	if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.HideWhenUninterruptible] then
		self:SetAlphaFromBoolean(
			self.castInformation.notInterruptible,
			0,
			C_CurveUtil.EvaluateColorValueFromBoolean(interruptDuration:IsZero(), opacity, 0)
		)
	end
end

-- runs at 10 Hz off the Ticker animation while shown; the bars themselves are timer driven
function AdvancedFocusCastBarMixin:OnTick()
	if self.interruptHidingDelayTimer ~= nil then
		return
	end

	local settings = AdvancedFocusCastBarSaved.Settings

	if settings.FeatureFlags[Private.Enum.FeatureFlag.ShowCastTime] then
		self.CastBar.CastTimeText:SetText(self.castInformation.duration:FormatRemainingDuration(castTimeFormatter))
	end

	-- ensure the following calls will have the expected opacity since they're all pointing to the same value
	local theOpacity = settings.Opacity

	if self.interruptId ~= nil then
		theOpacity = self:GetOpacityWithRangeCheck(theOpacity)
		self:SetAlpha(theOpacity)
		local interruptDuration = C_Spell.GetSpellCooldownDuration(self.interruptId)

		if interruptDuration == nil then
			return
		end

		self:SetAlphaFromFeatureFlag(interruptDuration, theOpacity)
		self:DeriveAndSetNextColor(interruptDuration)

		if RejectsUntaggedSecrets then
			return
		end

		self.CastBar.InterruptBar:SetValue(interruptDuration:GetRemainingDuration())

		self.CastBar.InterruptBar:SetAlphaFromBoolean(
			interruptDuration:IsZero(),
			0,
			C_CurveUtil.EvaluateColorValueFromBoolean(self.castInformation.notInterruptible, 0, theOpacity)
		)
		-- the soft hide immediately following this would override hiding the bar so return.
		return
	end

	-- soft hides the bar if the ending event is for some reason missing.
	-- needs to be this far down to avoid overlapping with out of range alpha
	self:SetAlphaFromBoolean(self.castInformation.duration:IsZero(), 0, theOpacity)
end

do
	-- LibCustomGlow's PixelGlow defaults, which this glow replicates
	local lineCount = 8
	local dashTextureSize = 64

	function AdvancedFocusCastBarMixin:LayoutGlow()
		local settings = AdvancedFocusCastBarSaved.Settings
		local glow = self.Glow
		local host = self
		local width, height = settings.Width, settings.Height

		if settings.FeatureFlags[Private.Enum.FeatureFlag.ShowBorder] then
			host = self.Border
			-- the border is anchored 1px outside the bar on every side
			width = width + 2
			height = height + 2
		end

		glow:ClearAllPoints()
		glow:SetAllPoints(host)
		glow:SetFrameLevel(host:GetFrameLevel() + 8)
		-- needed to layer above the glow
		self.CustomElementsFrame:SetFrameLevel(glow:GetFrameLevel() + 1)

		-- u runs clockwise along the perimeter from the top-left corner in dash spacings, so each side
		-- continues the pattern where the previous one ends and dashes flow around the corners
		local spacing = 2 * (width + height) / lineCount
		local topRight = width / spacing
		local bottomRight = (width + height) / spacing
		local bottomLeft = (2 * width + height) / spacing

		local length = math.min(math.floor((width + height) * (2 / lineCount - 0.1)), width, height)
		local row = math.max(1, math.min(dashTextureSize - 1, math.floor(length / spacing * dashTextureSize + 0.5)))
		-- stay inside the row so NEAREST filtering never samples a neighbour
		local top = (row + 0.25) / dashTextureSize
		local bottom = (row + 0.75) / dashTextureSize

		glow.Animation:Stop()
		glow.Top:SetTexCoord(0, topRight, top, bottom)
		glow.Right:SetTexCoord(topRight, top, bottomRight, top, topRight, bottom, bottomRight, bottom)
		glow.Bottom:SetTexCoord(bottomLeft, bottomRight, top, bottom)
		glow.Left:SetTexCoord(lineCount, top, bottomLeft, top, lineCount, bottom, bottomLeft, bottom)

		local r, g, b, a = CreateColorFromHexString(settings.ColorGlow):GetRGBA()

		for _, side in ipairs({ "Top", "Right", "Bottom", "Left" }) do
			glow[side]:SetVertexColor(r, g, b, a)
		end

		if glow:IsVisible() then
			glow.Animation:Play()
		end
	end
end

function AdvancedFocusCastBarMixin:ShowGlow(isImportant)
	self.Glow:Show()
	self.Glow:SetAlphaFromBoolean(isImportant)
end

function AdvancedFocusCastBarMixin:HideGlow()
	self.Glow:Hide()
end

function AdvancedFocusCastBarMixin:RefreshGlow()
	self:LayoutGlow()

	if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowImportantSpellsGlow] then
		self:ShowGlow(false)
	else
		self:HideGlow()
	end
end

function AdvancedFocusCastBarMixin:LoadConditionsProhibitExecution()
	if not AdvancedFocusCastBarSaved.Settings.LoadConditionRole[self.role] then
		return true
	end

	if not AdvancedFocusCastBarSaved.Settings.LoadConditionContentType[self.contentType] then
		return true
	end

	return false
end

function AdvancedFocusCastBarMixin:UnitIsIrrelevant()
	if not UnitExists(AdvancedFocusCastBarSaved.Settings.Unit) then
		return true
	end

	if
		AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.IgnoreFriendlies]
		and not UnitCanAttack("player", AdvancedFocusCastBarSaved.Settings.Unit)
	then
		return true
	end

	return false
end

do
	local eligibleInterrupts = {}

	do
		local playerClass = select(3, UnitClass("player"))

		local classInterruptMap = {
			[Constants.UICharacterClasses.Warrior] = { 6552 },
			[Constants.UICharacterClasses.Paladin] = { 96231, 31935 }, -- Rebuke must come before Avenger's Shield
			[Constants.UICharacterClasses.Hunter] = { 147362, 187707 },
			[Constants.UICharacterClasses.Rogue] = { 1766 },
			[Constants.UICharacterClasses.Priest] = { 15487 },
			[Constants.UICharacterClasses.DeathKnight] = { 47528 },
			[Constants.UICharacterClasses.Shaman] = { 57994 },
			[Constants.UICharacterClasses.Mage] = { 2139 },
			[Constants.UICharacterClasses.Warlock] = { 19647, 89766, 119910, 1276467, 132409 },
			[Constants.UICharacterClasses.Monk] = { 116705 },
			[Constants.UICharacterClasses.Druid] = { 38675, 78675, 106839 },
			[Constants.UICharacterClasses.DemonHunter] = { 183752 },
			[Constants.UICharacterClasses.Evoker] = { 351338 },
		}

		eligibleInterrupts = classInterruptMap[playerClass]
	end

	function AdvancedFocusCastBarMixin:DetectInterruptId()
		for i = 1, #eligibleInterrupts do
			local id = eligibleInterrupts[i]

			if
				C_SpellBook.IsSpellKnownOrInSpellBook(id)
				or C_SpellBook.IsSpellKnownOrInSpellBook(id, Enum.SpellBookSpellBank.Pet)
			then
				return id
			end
		end

		return nil
	end
end

function AdvancedFocusCastBarMixin:DeriveAndSetNextColor(interruptDuration)
	if self.interruptId == nil then
		return
	end

	local bool = (interruptDuration or C_Spell.GetSpellCooldownDuration(self.interruptId)):IsZero()

	self.castBarTexture:SetVertexColorFromBoolean(
		self.castInformation.notInterruptible,
		self.colors.Uninterruptible,
		C_CurveUtil.EvaluateColorFromBoolean(
			bool,
			self.colors.InterruptibleCanInterrupt,
			self.colors.InterruptibleCannotInterrupt
		)
	)
end

function AdvancedFocusCastBarMixin:QueryCastInformation()
	local duration = UnitCastingDuration(AdvancedFocusCastBarSaved.Settings.Unit)
	local isChannel = false

	if duration == nil then
		duration = UnitChannelDuration(AdvancedFocusCastBarSaved.Settings.Unit)
		isChannel = true
	end

	if duration == nil then
		return
	end

	local name, texture, notInterruptible, spellId

	if isChannel then
		_, name, texture, _, _, _, notInterruptible, spellId = UnitChannelInfo(AdvancedFocusCastBarSaved.Settings.Unit)
	else
		_, name, texture, _, _, _, _, notInterruptible, spellId =
			UnitCastingInfo(AdvancedFocusCastBarSaved.Settings.Unit)
	end

	return {
		duration = duration,
		isChannel = isChannel,
		name = name,
		texture = texture,
		notInterruptible = notInterruptible,
		isImportant = C_Spell.IsSpellImportant(spellId),
	}
end

function AdvancedFocusCastBarMixin:ProcessCastInformation()
	local duration = self.castInformation.duration
	local unfill = self.castInformation.isChannel
		and AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.UnfillChannels]

	local direction = unfill and Enum.StatusBarTimerDirection.RemainingTime
		or Enum.StatusBarTimerDirection.ElapsedTime

	self.CastBar:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, direction)

	if not RejectsUntaggedSecrets then
		-- the interrupt bar hangs off the positioner's fill edge, so the positioner tracks the cast like the bar
		self.CastBar.Positioner:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, direction)
		self.CastBar.InterruptBar:SetMinMaxValues(0, duration:GetTotalDuration())
	end

	self:AdjustDirection(self.castInformation.isChannel)

	self.Icon:SetTexture(self.castInformation.texture)
	self.CastBar.SpellNameText:SetText(self.castInformation.name)
	self:DeriveAndSetNextColor()

	if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowImportantSpellsGlow] then
		self:ShowGlow(self.castInformation.isImportant)
	else
		self:HideGlow()
	end

	-- interruptId won't change while the castbar is visible, so its set once outside to prevent spamming this
	if self.interruptId == nil then
		self.castBarTexture:SetVertexColorFromBoolean(
			self.castInformation.notInterruptible,
			self.colors.Uninterruptible,
			self.colors.InterruptibleCannotInterrupt
		)
	end

	-- presence means we're in edit mode
	if self.demoInterval == nil then
		self:UpdateTargetMarker()

		if self.interruptId ~= nil then
			local interruptDuration = C_Spell.GetSpellCooldownDuration(self.interruptId)

			if interruptDuration ~= nil then
				-- ensure initial opacity is correct when out of range.
				local theOpacity = AdvancedFocusCastBarSaved.Settings.Opacity
				theOpacity = self:GetOpacityWithRangeCheck(theOpacity)

				self:SetAlphaFromFeatureFlag(interruptDuration, theOpacity)
			end
		end

		if
			self.contentType ~= Private.Enum.ContentType.Raid
			and AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetName]
		then
			self:SetTargetNameVisibility(true)

			local spellTargetName = UnitSpellTargetName(AdvancedFocusCastBarSaved.Settings.Unit)

			if spellTargetName ~= nil then
				if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.UseTargetClassColor] then
					local class = UnitSpellTargetClass(AdvancedFocusCastBarSaved.Settings.Unit)

					if class then
						local color = C_ClassColor.GetClassColor(class)
						spellTargetName = color:WrapTextInColorCode(spellTargetName)
					end
				end

				self.CustomElementsFrame.TargetNameText:SetText(spellTargetName)
				self.CustomElementsFrame.TargetNameText:SetAlpha(1)
			else
				self.CustomElementsFrame.TargetNameText:SetAlpha(0)
			end
		else
			self:SetTargetNameVisibility(false)
		end
	else
		if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetMarker] then
			local index = math.random(0, 8)

			self.CustomElementsFrame.TargetMarker:SetShown(index > 0)

			if index > 0 then
				self:SetTargetMarkerIcon(index)
			end
		else
			self.CustomElementsFrame.TargetMarker:Hide()
		end

		if self:ShouldShowInterruptCooldown() then
			if math.random(0, 1) == 1 then
				-- outlasts the 3s preview loop so both the whole-second and sub-3s countdown formats show
				self.InterruptCooldown.Cooldown:SetCooldown(GetTime(), 5)
				self.InterruptCooldown.DesaturatedIcon:SetAlpha(1)
			else
				self.InterruptCooldown.Cooldown:Clear()
				self.InterruptCooldown.DesaturatedIcon:SetAlpha(0)
			end
		end

		local name = UnitName("player")
		if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.UseTargetClassColor] then
			local class = select(2, UnitClass("player"))

			if class then
				local color = C_ClassColor.GetClassColor(class)
				name = color:WrapTextInColorCode(name)
			end
		end

		self.CustomElementsFrame.TargetNameText:SetText(name)
		self:SetTargetNameVisibility(true)
	end
end

function AdvancedFocusCastBarMixin:PlayTTS(text)
	C_VoiceChat.SpeakText(self:FindAppropriateTTSVoiceID(), text, 3, C_TTSSettings.GetSpeechVolume())
end

function AdvancedFocusCastBarMixin:FindAppropriateTTSVoiceID()
	local expectsAlternateVoice = C_TTSSettings.GetSetting(Enum.TtsBoolSetting.AlternateSystemVoice)
	local voice = TextToSpeech_GetSelectedVoice(
		expectsAlternateVoice and Enum.TtsVoiceType.Alternate or Enum.TtsVoiceType.Standard
	)
	if voice == nil then
		voice = TextToSpeech_GetSelectedVoice(
			expectsAlternateVoice and Enum.TtsVoiceType.Standard or Enum.TtsVoiceType.Alternate
		)
	end

	if voice == nil then
		return C_TTSSettings.GetVoiceOptionID(Enum.TtsVoiceType.Standard)
	end

	return voice.voiceID
end

do
	local elapsedDuration = C_DurationUtil.CreateDuration()

	function AdvancedFocusCastBarMixin:QueueDelayedHide()
		-- for channel interrupts, the state has been cleared so we just use dummy values instead
		local now = GetTime()
		elapsedDuration:SetTimeSpan(now - 1, now)
		self.CastBar:SetTimerDuration(
			elapsedDuration,
			Enum.StatusBarInterpolation.Immediate,
			Enum.StatusBarTimerDirection.ElapsedTime
		)

		if not RejectsUntaggedSecrets then
			-- park the interrupt bar past the end instead of letting it follow the stopped cast
			self.CastBar.Positioner:SetTimerDuration(
				elapsedDuration,
				Enum.StatusBarInterpolation.Immediate,
				Enum.StatusBarTimerDirection.ElapsedTime
			)
		end

		self.CastBar:SetStatusBarColor(
			self.colors.InterruptibleCannotInterrupt.r,
			self.colors.InterruptibleCannotInterrupt.g,
			self.colors.InterruptibleCannotInterrupt.b
		)

		if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowImportantSpellsGlow] then
			self:ShowGlow(false)
		end

		local showCastTime = AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowCastTime]

		if showCastTime then
			self.CastBar.CastTimeText:Hide()
		end

		local showTargetName = AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowTargetName]

		if showTargetName then
			self:SetTargetNameVisibility(false)
		end

		self.interruptHidingDelayTimer = C_Timer.NewTimer(1, function()
			if showCastTime then
				self.CastBar.CastTimeText:Show()
			end

			if showTargetName then
				self:SetTargetNameVisibility(true)
			end

			self.CustomElementsFrame.InterruptSourceText:Hide()

			if not self.interruptHidingDelayTimer:IsCancelled() then
				self.interruptHidingDelayTimer:Cancel()
			end

			self.interruptHidingDelayTimer = nil
			self:Hide()
		end)
	end
end

function AdvancedFocusCastBarMixin:OnCastStartOrUpdate(event)
	if self:LoadConditionsProhibitExecution() or self:UnitIsIrrelevant() then
		return
	end

	self.castInformation = self:QueryCastInformation()

	if self.castInformation == nil then
		return
	end

	if self.interruptHidingDelayTimer ~= nil then
		self.interruptHidingDelayTimer:Invoke()
	end

	if
		event == "UNIT_SPELLCAST_START"
		or event == "UNIT_SPELLCAST_CHANNEL_START"
		or event == "UNIT_SPELLCAST_EMPOWER_START"
	then
		self:MaybePlayCastStartTTS()
	end

	self:ProcessCastInformation()
	self:Show()
end

function AdvancedFocusCastBarMixin:OnCastStopOrFail(event, ...)
	if
		self:LoadConditionsProhibitExecution()
		or self:UnitIsIrrelevant()
		or not self:IsShown()
		or self.interruptHidingDelayTimer ~= nil
	then
		return
	end

	local interruptedBy = nil

	if AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowInterruptSource] then
		if event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED" then
			interruptedBy = select(4, ...)
		elseif event == "UNIT_SPELLCAST_EMPOWER_STOP" then
			interruptedBy = select(5, ...)
		end
	end

	self.castInformation = self:QueryCastInformation()

	if self.castInformation == nil and interruptedBy == nil then
		self:Hide()

		return
	end

	local delayHiding = false

	if
		AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.ShowInterruptSource]
		and interruptedBy ~= nil
	then
		delayHiding = true

		local interruptName = UnitNameFromGUID(interruptedBy)
		local interruptColor = nil

		if
			AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.UseInterruptSourceClassColor]
			and interruptedBy ~= nil
		then
			local className = select(2, UnitClassFromGUID(interruptedBy))
			if className ~= nil then
				interruptColor = C_ClassColor.GetClassColor(className)
			end
		end

		if interruptColor == nil then
			interruptColor = CreateColor(1, 1, 1)
		end

		self.CustomElementsFrame.InterruptSourceText:SetFormattedText(
			Private.L.Settings.InterruptSourceText,
			interruptColor == nil and interruptName or interruptColor:WrapTextInColorCode(interruptName)
		)

		self.CustomElementsFrame.InterruptSourceText:Show()
	end

	if delayHiding then
		self:QueueDelayedHide()
	else
		-- when testing against yourself, this avoids breakage when the testing spell is in a macro trying to cast other stuff
		if event == "UNIT_SPELLCAST_FAILED" and UnitIsUnit(AdvancedFocusCastBarSaved.Settings.Unit, "player") then
			return
		end

		self:Hide()
	end
end

function AdvancedFocusCastBarMixin:OnWatchedUnitChanged()
	if self:LoadConditionsProhibitExecution() then
		return
	end

	if not UnitExists(AdvancedFocusCastBarSaved.Settings.Unit) then
		if self:IsShown() then
			self:Hide()
		end

		if
			AdvancedFocusCastBarSaved.Settings.FeatureFlags[Private.Enum.FeatureFlag.PlayTargetingTTSReminder]
			and self.contentType == Private.Enum.ContentType.Dungeon
		then
			-- delay this as focus target dying may imply leaving combat
			C_Timer.After(1, function()
				if InCombatLockdown() then
					self:PlayTTS(AdvancedFocusCastBarSaved.Settings.Unit)
				end
			end)
		end

		return
	end

	if self:UnitIsIrrelevant() then
		-- hide if focus moved to an irrelevant unit.
		if self:IsShown() then
			self:Hide()
		end

		return
	end

	self.castInformation = self:QueryCastInformation()

	if self.castInformation == nil then
		if self:IsShown() then
			self:Hide()
		end

		return
	end

	self:MaybePlayCastStartTTS()
	self:ProcessCastInformation()
	self:Show()
end

function AdvancedFocusCastBarMixin:OnInterruptibleChanged()
	if self:LoadConditionsProhibitExecution() then
		return
	end

	self.castInformation = self:QueryCastInformation()

	if self.castInformation == nil then
		self:Hide()
		return
	end

	self:DeriveAndSetNextColor()
end

function AdvancedFocusCastBarMixin:OnRaidTargetUpdate()
	self:UpdateTargetMarker()
end

function AdvancedFocusCastBarMixin:OnZoneOrSpecChanged(event)
	if
		event == "LOADING_SCREEN_DISABLED"
		and not UnitExists(AdvancedFocusCastBarSaved.Settings.Unit)
		and self:IsShown()
	then
		self:Hide()
	end

	local nextInterruptId = self:DetectInterruptId()

	if nextInterruptId ~= self.interruptId then
		self.interruptId = nextInterruptId

		if nextInterruptId ~= nil then
			local texture = C_Spell.GetSpellTexture(nextInterruptId)
			self.InterruptCooldown.Icon:SetTexture(texture)
			self.InterruptCooldown.DesaturatedIcon:SetTexture(texture)
		end

		self:AdjustIconLayout()
		self:AdjustSpellNameTextWidth()
		self:UpdateInterruptCooldown()

		Private.EventRegistry:TriggerEvent(Private.Enum.Events.SETTING_CHANGED, Private.Enum.Setting.FeatureFlag, {
			Private.Enum.FeatureFlag.HideWhenUninterruptible,
		})
	end

	local _, instanceType, difficultyId = GetInstanceInfo()
	-- equivalent to `instanceType == "none"`
	local nextContentType = Private.Enum.ContentType.OpenWorld

	if instanceType == "raid" then
		nextContentType = Private.Enum.ContentType.Raid
	elseif instanceType == "party" then
		if
			difficultyId == DifficultyUtil.ID.DungeonTimewalker
			or difficultyId == DifficultyUtil.ID.DungeonNormal
			or difficultyId == DifficultyUtil.ID.DungeonHeroic
			or difficultyId == DifficultyUtil.ID.DungeonMythic
			or difficultyId == DifficultyUtil.ID.DungeonChallenge
			or difficultyId == 205 -- follower dungeons
		then
			nextContentType = Private.Enum.ContentType.Dungeon
		end
	elseif instanceType == "pvp" then
		nextContentType = Private.Enum.ContentType.Battleground
	elseif instanceType == "arena" then
		nextContentType = Private.Enum.ContentType.Arena
	elseif instanceType == "scenario" then
		if difficultyId == 208 then
			nextContentType = Private.Enum.ContentType.Delve
		end
	end

	self.contentType = nextContentType

	local role = GetSpecializationRoleByID(PlayerUtil.GetCurrentSpecID())

	if role == "TANK" then
		self.role = Private.Enum.Role.Tank
	elseif role == "DAMAGER" then
		self.role = Private.Enum.Role.Damager
	else
		self.role = Private.Enum.Role.Healer
	end
end

function AdvancedFocusCastBarMixin:OnFirstFrameRendered()
	self.firstFrameTimestamp = GetTime()
	self:UnregisterEvent("FIRST_FRAME_RENDERED")
end

do
	local handlers = {
		UNIT_SPELLCAST_START = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,
		UNIT_SPELLCAST_DELAYED = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,
		UNIT_SPELLCAST_CHANNEL_START = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,
		UNIT_SPELLCAST_CHANNEL_UPDATE = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,
		UNIT_SPELLCAST_EMPOWER_START = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,
		UNIT_SPELLCAST_EMPOWER_UPDATE = AdvancedFocusCastBarMixin.OnCastStartOrUpdate,

		UNIT_SPELLCAST_STOP = AdvancedFocusCastBarMixin.OnCastStopOrFail,
		UNIT_SPELLCAST_FAILED = AdvancedFocusCastBarMixin.OnCastStopOrFail,
		UNIT_SPELLCAST_INTERRUPTED = AdvancedFocusCastBarMixin.OnCastStopOrFail,
		UNIT_SPELLCAST_CHANNEL_STOP = AdvancedFocusCastBarMixin.OnCastStopOrFail,
		UNIT_SPELLCAST_EMPOWER_STOP = AdvancedFocusCastBarMixin.OnCastStopOrFail,

		PLAYER_FOCUS_CHANGED = AdvancedFocusCastBarMixin.OnWatchedUnitChanged,
		PLAYER_TARGET_CHANGED = AdvancedFocusCastBarMixin.OnWatchedUnitChanged,

		UNIT_SPELLCAST_INTERRUPTIBLE = AdvancedFocusCastBarMixin.OnInterruptibleChanged,
		UNIT_SPELLCAST_NOT_INTERRUPTIBLE = AdvancedFocusCastBarMixin.OnInterruptibleChanged,

		RAID_TARGET_UPDATE = AdvancedFocusCastBarMixin.OnRaidTargetUpdate,

		SPELL_UPDATE_COOLDOWN = AdvancedFocusCastBarMixin.OnSpellUpdateCooldown,
		PET_BAR_UPDATE_COOLDOWN = AdvancedFocusCastBarMixin.OnSpellUpdateCooldown,

		ZONE_CHANGED_NEW_AREA = AdvancedFocusCastBarMixin.OnZoneOrSpecChanged,
		LOADING_SCREEN_DISABLED = AdvancedFocusCastBarMixin.OnZoneOrSpecChanged,
		PLAYER_SPECIALIZATION_CHANGED = AdvancedFocusCastBarMixin.OnZoneOrSpecChanged,
		UPDATE_INSTANCE_INFO = AdvancedFocusCastBarMixin.OnZoneOrSpecChanged,
		UNIT_PET = AdvancedFocusCastBarMixin.OnZoneOrSpecChanged,

		-- custom event routed through Private.EventRegistry; identical to the
		-- LibEditMode "layout" callback, so reuse that handler.
		[Private.Enum.Events.EDIT_MODE_POSITION_CHANGED] = AdvancedFocusCastBarMixin.RestoreEditModePosition,

		FIRST_FRAME_RENDERED = AdvancedFocusCastBarMixin.OnFirstFrameRendered,
	}

	function AdvancedFocusCastBarMixin:OnEvent(event, ...)
		local handler = handlers[event]

		if handler then
			handler(self, event, ...)
		end
	end
end

table.insert(Private.LoginFnQueue, function()
	CreateFrame("Frame", "AdvancedFocusCastBarParent", UIParent, "AdvancedFocusCastBarFrameTemplate")
end)
