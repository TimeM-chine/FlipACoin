local Replicated = game:GetService("ReplicatedStorage")

local LocalizationStrings = require(Replicated.modules.LocalizationStrings)

local Localization = {}

local languageChangedEvent = Instance.new("BindableEvent")
local currentLanguage = LocalizationStrings.DefaultLanguage or "en"
local warnedMissingKeys = {}

Localization.LanguageChanged = languageChangedEvent.Event

function Localization.GetLanguage()
	return currentLanguage
end

function Localization.SetLanguage(languageCode)
	local normalizedLanguage = Localization.NormalizeLanguage(languageCode)
	if normalizedLanguage == currentLanguage then
		return currentLanguage
	end

	currentLanguage = normalizedLanguage
	languageChangedEvent:Fire(currentLanguage)
	return currentLanguage
end

function Localization.NormalizeLanguage(languageCode)
	local code = tostring(languageCode or "")
	if LocalizationStrings.Text[code] then
		return code
	end

	return LocalizationStrings.FallbackLanguage or "en"
end

function Localization.GetLanguages()
	return LocalizationStrings.Languages
end

function Localization.GetLanguageLabel(languageCode)
	local normalizedLanguage = Localization.NormalizeLanguage(languageCode)
	for _, languageInfo in ipairs(LocalizationStrings.Languages) do
		if languageInfo.code == normalizedLanguage then
			return Localization.T(languageInfo.labelKey)
		end
	end
	return normalizedLanguage
end

function Localization.T(key, params, languageCode)
	local language = Localization.NormalizeLanguage(languageCode or currentLanguage)
	local fallbackLanguage = LocalizationStrings.FallbackLanguage or "en"
	local textByLanguage = LocalizationStrings.Text[language] or {}
	local fallbackTextByLanguage = LocalizationStrings.Text[fallbackLanguage] or {}
	local template = textByLanguage[key] or fallbackTextByLanguage[key]

	if not template then
		if not warnedMissingKeys[key] then
			warn(`[Localization] Missing text key: {tostring(key)}`)
			warnedMissingKeys[key] = true
		end
		return tostring(key)
	end

	return Localization.Format(template, params)
end

function Localization.Format(template, params)
	if not params then
		return template
	end

	return (string.gsub(template, "{([%w_]+)}", function(paramName)
		local value = params[paramName]
		if value == nil then
			return "{" .. paramName .. "}"
		end
		return tostring(value)
	end))
end

function Localization.ApplyGui(root)
	if not root then
		return
	end

	Localization.ApplyGuiObject(root)
	for _, descendant in ipairs(root:GetDescendants()) do
		Localization.ApplyGuiObject(descendant)
	end
end

function Localization.ApplyGuiObject(guiObject)
	local textKey = guiObject:GetAttribute("LocTextKey")
	if textKey and (guiObject:IsA("TextLabel") or guiObject:IsA("TextButton") or guiObject:IsA("TextBox")) then
		guiObject.Text = Localization.T(textKey)
	end

	local placeholderKey = guiObject:GetAttribute("LocPlaceholderKey")
	if placeholderKey and guiObject:IsA("TextBox") then
		guiObject.PlaceholderText = Localization.T(placeholderKey)
	end
end

function Localization.SetTextKey(guiObject, key)
	guiObject:SetAttribute("LocTextKey", key)
	Localization.ApplyGuiObject(guiObject)
end

function Localization.SetPlaceholderKey(textBox, key)
	textBox:SetAttribute("LocPlaceholderKey", key)
	Localization.ApplyGuiObject(textBox)
end

return Localization
