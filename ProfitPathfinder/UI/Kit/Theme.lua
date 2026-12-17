local _, PP = ...

-- Design tokens. Tailwind-like: slate neutrals, one sky accent, emerald/rose/amber for meaning.
local Theme = {}
PP.Theme = Theme

local function hex(h, a)
  return {
    tonumber(h:sub(1, 2), 16) / 255,
    tonumber(h:sub(3, 4), 16) / 255,
    tonumber(h:sub(5, 6), 16) / 255,
    a or 1,
  }
end
Theme.hex = hex

Theme.color = {
  bg = hex("0b1120", 0.97),     -- window
  surface = hex("111827"),       -- cards
  surfaceHover = hex("1a2333"),
  raised = hex("1e293b"),        -- inputs, chips
  raisedHover = hex("273449"),
  border = hex("1f2a3c"),
  borderStrong = hex("334155"),
  text = hex("f1f5f9"),
  textMuted = hex("94a3b8"),
  textFaint = hex("64748b"),
  accent = hex("38bdf8"),
  accentStrong = hex("0ea5e9"),
  accentSoft = hex("38bdf8", 0.14),
  success = hex("34d399"),
  successSoft = hex("34d399", 0.14),
  warning = hex("fbbf24"),
  warningSoft = hex("fbbf24", 0.14),
  danger = hex("fb7185"),
  dangerSoft = hex("fb7185", 0.14),
}

-- tone -> { fg, soft bg }
Theme.tone = {
  neutral = { Theme.color.textMuted, hex("94a3b8", 0.12) },
  accent = { Theme.color.accent, Theme.color.accentSoft },
  success = { Theme.color.success, Theme.color.successSoft },
  warning = { Theme.color.warning, Theme.color.warningSoft },
  danger = { Theme.color.danger, Theme.color.dangerSoft },
}

-- 4px spacing scale: Theme.space(4) == 16
function Theme.space(n) return n * 4 end

Theme.radius = { sm = 4, md = 6, lg = 8, xl = 12 }

Theme.size = { xs = 10, sm = 11, base = 12, md = 13, lg = 15, xl = 18, xxl = 24 }

local FONT_DIR = "Interface\\AddOns\\ProfitPathfinder\\Media\\Fonts\\"
Theme.font = {
  regular = FONT_DIR .. "Inter-Regular.ttf",
  medium = FONT_DIR .. "Inter-Medium.ttf",
  semibold = FONT_DIR .. "Inter-SemiBold.ttf",
  bold = FONT_DIR .. "Inter-Bold.ttf",
}

Theme.media = {
  circle = "Interface\\AddOns\\ProfitPathfinder\\Media\\Circle",
  white = "Interface\\Buttons\\WHITE8X8",
}

function Theme.SetFont(fontString, size, weight)
  local px = Theme.size[size] or size or Theme.size.base
  -- Older clients return nothing from SetFont; only an explicit false means the file failed.
  if fontString:SetFont(Theme.font[weight or "regular"], px, "") == false then
    fontString:SetFont(STANDARD_TEXT_FONT, px, "")
  end
end

-- Composite a translucent color onto the window background, so stacked layers (border under
-- fill) don't show through each other.
function Theme.Opaque(c)
  local a = c[4] or 1
  if a >= 1 then return c end
  local bg = Theme.color.bg
  return { c[1] * a + bg[1] * (1 - a), c[2] * a + bg[2] * (1 - a), c[3] * a + bg[3] * (1 - a), 1 }
end

function Theme.HexOf(c)
  return string.format("%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255)
end

-- Wrap text in a color escape: Theme.Colorize("hi", Theme.color.accent)
function Theme.Colorize(text, c)
  return "|cff" .. Theme.HexOf(c) .. text .. "|r"
end
