---@meta

---@class AdvancedFocusCastBar
---@field EventRegistry CallbackRegistryMixin
---@field Events table<string, string>
---@field Enum AdvancedFocusCastBarEnums
---@field Settings AdvancedFocusCastBarSettings
---@field LoginFnQueue table<number, function>
---@field L table<string, table<string, string|nil>>

---@class AdvancedFocusCastBarEnums

---@class SliderSettings
---@field min number
---@field max number
---@field step number

---@class FramePosition
---@field point string
---@field x number
---@field y number

---@class SavedVariables
---@field Settings AdvancedFocusCastBarSettings

---@class AdvancedFocusCastBarSettings
---@field Width number
---@field Height number
---@field LoadConditionContentType table<ContentType, boolean>
---@field LoadConditionRole table<Role, boolean>
---@field Opacity number
---@field Texture string
---@field Point Point
---@field OffsetX number
---@field OffsetY number
---@field ColorUninterruptible string
---@field ColorInterruptibleCanInterrupt string
---@field ColorInterruptibleCannotInterrupt string
---@field ColorInterruptTick string
---@field ColorGlow string
---@field Font string
---@field FontSize number
---@field TickWidth number
---@field BackgroundOpacity number
---@field OutOfRangeOpacity number
---@field CustomTextsPosition CustomTextsPosition
---@field FontFlags table<FontFlags, boolean>
---@field Unit Unit
---@field FeatureFlags table<FeatureFlag, boolean>
---@field SecondaryFontScale number
---@field TargetMarkerScale number
---@field CustomTTSOnCastStartText string
---@field CustomSound number|string

---@class AdvancedFocusCastBarSettings
---@field GetDefaultSettings fun(): AdvancedFocusCastBarSettings

---@class InterruptBar : StatusBar
---@field Tick Texture

---@class CustomCastBar : StatusBar
---@field Background Texture
---@field SpellNameText FontString
---@field CastTimeText FontString
---@field InterruptBar InterruptBar
---@field Positioner StatusBar
---@field Mask MaskTexture

---@class CastInformation
---@field duration LuaDurationObject
---@field isChannel boolean
---@field name string -- secret
---@field texture number -- secret
---@field notInterruptible boolean -- secret
---@field isImportant boolean -- secret

---@class AdvancedFocusCastBarCustomElementsFrame : Frame
---@field TargetMarker Texture|FontString -- TargetMarkerText from 12.2
---@field TargetMarkerText FontString
---@field TargetNameText FontString
---@field InterruptSourceText FontString

---@class AdvancedFocusCastBarInterruptCooldown : Frame
---@field Icon Texture
---@field DesaturatedIcon Texture
---@field Cooldown Cooldown

---@class AdvancedFocusCastBarPixelGlow : Frame
---@field Top Texture
---@field Right Texture
---@field Bottom Texture
---@field Left Texture
---@field Animation AnimationGroup

---@class AdvancedFocusCastBarColors
---@field Uninterruptible colorRGBA
---@field InterruptibleCanInterrupt colorRGBA
---@field InterruptibleCannotInterrupt colorRGBA
---@field InterruptTick colorRGBA

---@class EditModeSelection : Frame
---@field Label FontString

---@class AdvancedFocusCastBarMixin : Frame
---@field Icon Texture
---@field CastBar CustomCastBar
---@field InterruptCooldown AdvancedFocusCastBarInterruptCooldown
---@field Border BackdropTemplate
---@field Glow AdvancedFocusCastBarPixelGlow
---@field Ticker AnimationGroup
---@field CustomElementsFrame AdvancedFocusCastBarCustomElementsFrame
---@field Selection EditModeSelection
---@field private interruptId number?
---@field private contentType number?
---@field private role number?
---@field private castInformation CastInformation?
---@field private colors AdvancedFocusCastBarColors
---@field private demoInterval table?
---@field private firstFrameTimestamp number
---@field private interruptHidingDelayTimer FunctionContainer?
---@field private castBarTexture Texture
---@field private directionMode number?
---@field private events table<WowEvent>
---@field OnLoad fun(self: AdvancedFocusCastBarMixin)
---@field IsPastLoadingScreen fun(self: AdvancedFocusCastBarMixin): boolean
---@field ToggleTargetMarkerIntegration fun(self: AdvancedFocusCastBarMixin)
---@field UpdateTargetMarker fun(self: AdvancedFocusCastBarMixin)
---@field SetTargetMarkerIcon fun(self: AdvancedFocusCastBarMixin, index: number)
---@field AdjustIconLayout fun(self: AdvancedFocusCastBarMixin)
---@field ShouldShowInterruptCooldown fun(self: AdvancedFocusCastBarMixin): boolean
---@field ToggleInterruptCooldownIntegration fun(self: AdvancedFocusCastBarMixin)
---@field UpdateInterruptCooldown fun(self: AdvancedFocusCastBarMixin)
---@field OnSpellUpdateCooldown fun(self: AdvancedFocusCastBarMixin, event: string, spellID: number?, baseSpellID: number?)
---@field OnShow fun(self: AdvancedFocusCastBarMixin)
---@field OnHide fun(self: AdvancedFocusCastBarMixin)
---@field OnSettingsChange fun(self: AdvancedFocusCastBarMixin, key: Setting, value: any)
---@field ToggleTargetNameVisibility fun(self: AdvancedFocusCastBarMixin)
---@field SetFontAndFontSize fun(self: AdvancedFocusCastBarMixin)
---@field RestoreEditModePosition fun(self: AdvancedFocusCastBarMixin)
---@field OnEditModePositionChange fun(self: AdvancedFocusCastBarMixin, frame: Frame, layoutName: string, point: string, x: number, y: number)
---@field LoopPreview fun(self: AdvancedFocusCastBarMixin)
---@field ToggleDemo fun(self: AdvancedFocusCastBarMixin)
---@field OnEditModeEnter fun(self: AdvancedFocusCastBarMixin)
---@field OnEditModeExit fun(self: AdvancedFocusCastBarMixin)
---@field OnTick fun(self: AdvancedFocusCastBarMixin)
---@field LayoutGlow fun(self: AdvancedFocusCastBarMixin)
---@field ShowGlow fun(self: AdvancedFocusCastBarMixin, isImportant: boolean)
---@field HideGlow fun(self: AdvancedFocusCastBarMixin)
---@field LoadConditionsProhibitExecution fun(self: AdvancedFocusCastBarMixin): boolean
---@field UnitIsIrrelevant fun(self: AdvancedFocusCastBarMixin): boolean
---@field DetectInterruptId fun(self: AdvancedFocusCastBarMixin): number?
---@field DeriveAndSetNextColor fun(self: AdvancedFocusCastBarMixin, interruptDuration: LuaDurationObject?)
---@field QueryCastInformation fun(self: AdvancedFocusCastBarMixin): CastInformation?
---@field ProcessCastInformation fun(self: AdvancedFocusCastBarMixin)
---@field FindAppropriateTTSVoiceID fun(self: AdvancedFocusCastBarMixin): number
---@field OnEvent fun(self: AdvancedFocusCastBarMixin, event: string, ...)
---@field OnCastStartOrUpdate fun(self: AdvancedFocusCastBarMixin, event: string)
---@field OnCastStopOrFail fun(self: AdvancedFocusCastBarMixin, event: string, ...)
---@field OnWatchedUnitChanged fun(self: AdvancedFocusCastBarMixin)
---@field OnInterruptibleChanged fun(self: AdvancedFocusCastBarMixin)
---@field OnRaidTargetUpdate fun(self: AdvancedFocusCastBarMixin)
---@field OnZoneOrSpecChanged fun(self: AdvancedFocusCastBarMixin, event: string)
---@field OnFirstFrameRendered fun(self: AdvancedFocusCastBarMixin)
---@field RefreshGlow fun(self: AdvancedFocusCastBarMixin)
---@field GetRandomIcon fun(self: AdvancedFocusCastBarMixin): number
---@field AdjustSpellNameTextWidth fun(self: AdvancedFocusCastBarMixin)
---@field AdjustDirection fun(self: AdvancedFocusCastBarMixin, isChannel: boolean)
---@field AdjustCustomTextsPosition fun(self: AdvancedFocusCastBarMixin)
---@field QueueDelayedHide fun(self: AdvancedFocusCastBarMixin)
---@field ToggleUnitIntegration fun(self: AdvancedFocusCastBarMixin)
---@field SetTargetNameVisibility fun(self: AdvancedFocusCastBarMixin, bool: boolean)
---@field GetMaybeColoredUnitName fun(self: AdvancedFocusCastBarMixin, unit: string): string
---@field SetAlphaFromFeatureFlag fun(self: AdvancedFocusCastBarMixin, interruptDuration: LuaDurationObject, opacity: number)
---@field PlayTTS fun(self: AdvancedFocusCastBarMixin, text: string)

-------- library types

---@class LibEditModeSetting
---@field name string
---@field kind string|number
---@field desc string?
---@field default number|string|boolean|table
---@field disabled boolean?

---@class LibEditModeGetterSetter
---@field set fun(layoutName: string, value: number|string|boolean|table, fromReset: boolean)
---@field get fun(layoutName: string): number|string|boolean|table

---@class LibEditModeButton
---@field text string
---@field click function

---@class LibEditModeCheckbox : LibEditModeSetting, LibEditModeGetterSetter

---@class LibEditModeDropdownBase : LibEditModeSetting
---@field generator fun(owner, rootDescription, data)
---@field height number?
---@field multiple boolean?

---@class LibEditModeDropdownGenerator : LibEditModeDropdownBase
---@field generator fun(owner, rootDescription, data)

---@class LibEditModeDropdownSet : LibEditModeDropdownBase
---@field set fun(layoutName: string, value: number|string|boolean|table, fromReset: boolean)

---@alias LibEditModeDropdown LibEditModeDropdownGenerator | LibEditModeDropdownSet

---@class LibEditModeSlider : LibEditModeSetting, LibEditModeGetterSetter
---@field minValue number?
---@field maxValue number?
---@field valueStep number?
---@field formatter (fun(value: number): string)|nil

---@class LibEditModeColorPicker : LibEditModeSetting, LibEditModeGetterSetter
---@field hasOpacity boolean?

-------- type patches

---@class LuaDurationObject
---@field Assign fun(self: LuaDurationObject, other: LuaDurationObject)
---@field copy fun(self: LuaDurationObject): LuaDurationObject
---@field EvaluateElapsedPercent fun(self: LuaDurationObject, curve: LuaCurveObject, modifier: number?): number
---@field EvaluateRemainingPercent fun(self: LuaDurationObject, curve: LuaCurveObject, modifier: number?): number
---@field FormatRemainingDuration fun(self: LuaDurationObject, formatter: LuaNumericRuleFormatter, modifier: number?): string
---@field GetElapsedDuration fun(self: LuaDurationObject, modifier: number?): number
---@field GetElapsedPercent fun(self: LuaDurationObject, modifier: number?): number
---@field GetEndTime fun(self: LuaDurationObject, modifier: number?): number
---@field GetModRate fun(self: LuaDurationObject): number
---@field GetRemainingDuration fun(self: LuaDurationObject, modifier: number?): number
---@field GetRemainingPercent fun(self: LuaDurationObject, modifier: number?): number
---@field GetStartTime fun(self: LuaDurationObject, modifier: number?): number
---@field GetTotalDuration fun(self: LuaDurationObject, modifier: number?): number
---@field HasSecretValues fun(self: LuaDurationObject): boolean
---@field IsZero fun(self: LuaDurationObject): boolean
---@field Reset fun(self: LuaDurationObject)
---@field SetTimeFromEnd fun(self: LuaDurationObject, endTime: number, duration: number, modRate: number?)
---@field SetTimeFromStart fun(self: LuaDurationObject, startTime: number, duration: number, modRate: number?)
---@field SetTimeSpan fun(self: LuaDurationObject, startTime: number, endTime: number)
---@field SetToDefaults fun(self: LuaDurationObject)

---@class LuaNumericRuleBreakpoint
---@field threshold number
---@field step number
---@field format string

---@class LuaNumericRuleFormatter
---@field SetBreakpoints fun(self: LuaNumericRuleFormatter, breakpoints: LuaNumericRuleBreakpoint[])

---@class Frame
---@field SetAlphaFromBoolean fun(self: Frame, bool: boolean, alphaIfTrue: number?, alphaIfFalse: number?)
---@field SetShown fun(self: Frame, bool: boolean)

---@class FontString
---@field SetAlphaFromBoolean fun(self: FontString, bool: boolean, alphaIfTrue: number?, alphaIfFalse: number?)

---@param unit string
---@return LuaDurationObject|nil
function UnitCastingDuration(unit)
	return {}
end

---@param unit string
---@return LuaDurationObject|nil
function UnitChannelDuration(unit)
	return {}
end

---@class PlayerUtil
---@field GetCurrentSpecID fun(): number?

---@type PlayerUtil
PlayerUtil = {
	GetCurrentSpecID = function()
		return nil
	end,
}

---@class Texture
---@field SetVertexColorFromBoolean fun(self: Texture, bool: boolean, colorIfTrue: colorRGBA, colorIfFalse: colorRGBA)

---@class ScriptRegion
---@field SetRoundLayoutToNearestPixel fun(self: ScriptRegion, enabled: boolean)

---@class BackdropTemplate : Frame
---@field SetShown fun(self: BackdropTemplate, bool: boolean)

---@class IconDataProviderMixin
---@field GetRandomIcon fun(self: IconDataProviderMixin): number

IconDataProviderMixin = {
	GetRandomIcon = function()
		return 1
	end,
}

---@type string?
GAME_LOCALE = nil

PixelUtil = {
	SetRoundLayoutToNearestPixelRecursively =
		---@param frame Frame
		---@param enabled boolean
		function(frame, enabled) end,
}
