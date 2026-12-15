--// $Id: Hub-Escape.lua 1314 2012-05-08 19:16:53Z en_dator $
--[[
	FlexHub is a server-software for the Direct Connect P2P Network.

	Copyright (C) 2011 Daywalker™ and FlipFlop™, dev@flexhub.org

    This file is part of FlexHub.

    FlexHub is free software: you can redistribute it and/or modify
    it under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    FlexHub is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Affero General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with FlexHub.  If not, see <http://www.gnu.org/licenses/agpl.txt>.
]]--


tHubFiles["Hub-Escape.lua"] = {
	["sRev"] = "$Rev: 1314 $",
	["bRestart"] = false,
	["sPath"] = "./core/Hub-Escape.lua",
	}

tEsc = {

["Escape"] = function(self,sText, invert)
	-- Windows escape. Nevermind if it appears crappy on linux, it doesn't need it.
	tWinChars = {
	["â‚¬"] = "€", ["â€‘"] = "‚", ["â€ž"] = "„", ["â€¦"] = "…", ["â€ "] = "†", ["â€¡"] = "‡", ["â€°"] = "‰", ["Å "] = "Š",
	["â€¹"] = "‹", ["Å‘"] = "Œ", ["Å¤"] = "", ["Å½"] = "Ž", ["Å¹"] = "", ["â€˜"] = "‘", ["â€™"] = "’", ["â€œ"] = "“",
	["â€"] = "”", ["â€¢"] = "•", ["â€“"] = "–", ["â€”"] = "—", ["â„¢"] = "™", ["Å¡"] = "‘", ["â€º"] = "›", ["Å›"] = "œ",
	["Å¥"] = "", ["Å¾"] = "ž", ["Åº"] = "Ÿ", ["Ë‡"] = "¡", ["Ë˜"] = "¢", ["Å"] = "£", ["Ä„"] = "¥", ["Åž"] = "ª", ["Å»"] = "¯",
	["Ë›"] = "²", ["Å‚"] = "³", ["Ä…"] = "¹", ["ÅŸ"] = "º", ["Ä½"] = "¼", ["Ë"] = "½", ["Ä¾"] = "¾", ["Å¼"] = "¿", ["Å”"] = "À",
	["Ã"] = "Á", ["Ã‚"] = "Â", ["Ä‚"] = "Ã", ["Ã„"] = "Ä", ["Ä¹"] = "Å", ["Ä†"] = "Æ", ["Ã‡"] = "Ç", ["ÄŒ"] = "È", ["Ã‰"] = "É",
	["Ä˜"] = "Ê", ["Ã‹"] = "Ë", ["Ä‘"] = "Ì", ["Ã"] = "Í", ["ÃŽ"] = "Î", ["ÄŽ"] = "Ï", ["Ä"] = "Ð", ["Åƒ"] = "Ñ", ["Å‡"] = "Ò",
	["Ã“"] = "Ó", ["Ã”"] = "Ô", ["Å"] = "Õ", ["Ã–"] = "Ö", ["Ã—"] = "×", ["Å˜"] = "Ø", ["Å®"] = "Ù", ["Ã‘"] = "Ú", ["Å°"] = "Û",
	["Ãœ"] = "Ü", ["Ã"] = "Ý", ["Å¢"] = "Þ", ["ÃŸ"] = "ß", ["Å•"] = "à", ["Ã¡"] = "á", ["Ã¢"] = "â", ["Äƒ"] = "ã", ["Ã¤"] = "ä",
	["Äº"] = "å", ["Ä‡"] = "æ", ["Ã§"] = "ç", ["Ä"] = "è", ["Ã©"] = "é", ["Ä™"] = "ê", ["Ã«"] = "ë", ["Ä›"] = "ì", ["Ã­"] = "í",
	["Ã®"] = "î", ["Ä"] = "ï", ["Ä‘"] = "ð", ["Å„"] = "ñ", ["Åˆ"] = "ò", ["Ã³"] = "ó", ["Ã´"] = "ô", ["Å‘"] = "õ", ["Ã¶"] = "ö",
	["Ã·"] = "÷", ["Å™"] = "ø", ["Å¯"] = "ù", ["Ãº"] = "ú", ["Å±"] = "û", ["Ã¼"] = "ü", ["Ã½"] = "ý", ["Å£"] = "þ", ["Ë™"] = "ÿ"
	}
	-- Linux escape. It should appear correctly (each value has to appear one character). If not, convert to UTF8 w/o BOM
	tNixChars = {
	[128] = "€",[129] = "",[130] = "‚",[131] = "?",[132] = "„",[133] = "…",[134] = "†",[135] = "‡",[136] = "?",
	[137] = "‰",[138] = "Š",[139] = "‹",[140] = "S",[141] = "T",[142] = "Ž",[143] = "Z",[144] = "",[145] = "‘",
	[146] = "’",[147] = "“",[148] = "”",[149] = "•",[150] = "–",[151] = "—",[152] = "?",[153] = "™",[154] = "š",
	[155] = "›",[156] = "s",[157] = "t",[158] = "ž",[159] = "z",[160] = " ",[161] = "?",[162] = "?",[163] = "L",
	[164] = "¤",[165] = "A",[166] = "¦",[167] = "§",[168] = "¨",[169] = "©",[170] = "S",[171] = "«",[172] = "¬",
	[173] = "­",[174] = "®",[175] = "Z",[176] = "°",[177] = "±",[178] = "?",[179] = "l",[180] = "´",[181] = "µ",
	[182] = "¶",[183] = "·",[184] = "¸",[185] = "a",[186] = "s",[187] = "»",[188] = "L",[189] = "?",[190] = "l",
	[191] = "z",[192] = "R",[193] = "Á",[194] = "Â",[195] = "A",[196] = "Ä",[197] = "L",[198] = "C",[199] = "Ç",
	[200] = "C",[201] = "É",[202] = "E",[203] = "Ë",[204] = "E",[205] = "Í",[206] = "Î",[207] = "D",[208] = "Ð",
	[209] = "N",[210] = "N",[211] = "Ó",[212] = "Ô",[213] = "O",[214] = "Ö",[215] = "×",[216] = "R",[217] = "U",
	[218] = "Ú",[219] = "U",[220] = "Ü",[221] = "Ý",[222] = "T",[223] = "ß",[224] = "r",[225] = "á",[226] = "â",
	[227] = "a",[228] = "ä",[229] = "l",[230] = "c",[231] = "ç",[232] = "c",[233] = "é",[234] = "e",[235] = "ë",
	[236] = "e",[237] = "í",[238] = "î",[239] = "d",[240] = "d",[241] = "n",[242] = "n",[243] = "ó",[244] = "ô",
	[245] = "o",[246] = "ö",[247] = "÷",[248] = "r",[249] = "u",[250] = "ú",[251] = "u",[252] = "ü",[253] = "ý",
	[254] = "t",[255] = "?",
	}
	if not invert then
		if sText and _OS == "Windows" then
			for k,v in pairs(tWinChars) do
				sText = sText:gsub(k,v)
			end
			sText = sText:gsub("Â(.)","%1")
		elseif sText then
			sText = string.gsub(sText,".",function(c)
				if string.byte(c) >= 128 then
					return tNixChars[string.byte(c)] or c
				else
					return c
				end
			end)
		else
			WriteDebug("Escape error: sText = nil")
			sText = ""
		end
	else
		if sText and _OS == "Windows" then
			for k,v in pairs(tNixChars) do
				sText = sText:gsub(v,k)
			end
--            sText = sText:gsub("Ã‚(.)","%1")      -- dunno if this will work when commented out... don't know how to revert it
		elseif sText then
			tFuncs:Debug("Linux reverse escaping not implemented yet")
		else
			WriteDebug("Escape error: sText = nil")
			sText = ""
		end
	end
--~ 	collectgarbage("collect")
	return sText
end,
}

--[[  old
["Escape"] = function(self,sText, invert)
	-- Windows escape. Nevermind if it appears crappy on linux, it doesn't need it.
	tWinChars = {
	["â‚¬"] = "€", ["â€š"] = "‚", ["â€ž"] = "„", ["â€¦"] = "…", ["â€ "] = "†", ["â€?"] = "‡", ["â€°"] = "‰", ["L "] = "Š",
	["â€a"] = "‹", ["Lš"] = "S", ["L¤"] = "T", ["L?"] = "Ž", ["La"] = "Z", ["â€?"] = "‘", ["â€™"] = "’", ["â€s"] = "“",
	["â€t"] = "”", ["â€?"] = "•", ["â€“"] = "–", ["â€”"] = "—", ["â„?"] = "™", ["L?"] = "š", ["â€s"] = "›", ["L›"] = "s",
	["LA"] = "t", ["Ll"] = "ž", ["Ls"] = "z", ["Ë‡"] = "?", ["Ë?"] = "?", ["L"] = "L", ["Ä„"] = "A", ["Lž"] = "S", ["L»"] = "Z",
	["Ë›"] = "?", ["L‚"] = "l", ["Ä…"] = "a", ["Lz"] = "s", ["Ä?"] = "L", ["Ët"] = "?", ["Äl"] = "l", ["LL"] = "z", ["L”"] = "R",
	["A"] = "Á", ["A‚"] = "Â", ["Ä‚"] = "A", ["A„"] = "Ä", ["Äa"] = "L", ["Ä†"] = "C", ["A‡"] = "Ç", ["ÄS"] = "C", ["A‰"] = "É",
	["Ä?"] = "E", ["A‹"] = "Ë", ["Äš"] = "E", ["AT"] = "Í", ["AŽ"] = "Î", ["ÄŽ"] = "D", ["Ä"] = "Ð", ["L?"] = "N", ["L‡"] = "N",
	["A“"] = "Ó", ["A”"] = "Ô", ["L"] = "O", ["A–"] = "Ö", ["A—"] = "×", ["L?"] = "R", ["L®"] = "U", ["Aš"] = "Ú", ["L°"] = "U",
	["As"] = "Ü", ["At"] = "Ý", ["L?"] = "T", ["Az"] = "ß", ["L•"] = "r", ["A?"] = "á", ["A?"] = "â", ["Ä?"] = "a", ["A¤"] = "ä",
	["Äs"] = "l", ["Ä‡"] = "c", ["A§"] = "ç", ["ÄT"] = "c", ["A©"] = "é", ["Ä™"] = "e", ["A«"] = "ë", ["Ä›"] = "e", ["A­"] = "í",
	["A®"] = "î", ["ÄZ"] = "d", ["Ä‘"] = "d", ["L„"] = "n", ["L?"] = "n", ["Al"] = "ó", ["A´"] = "ô", ["L‘"] = "o", ["A¶"] = "ö",
	["A·"] = "÷", ["L™"] = "r", ["LZ"] = "u", ["As"] = "ú", ["L±"] = "u", ["AL"] = "ü", ["A?"] = "ý", ["LL"] = "t", ["Ë™"] = "?"
	}
	-- Linux escape. It should appear correctly (each value has to appear one character). If not, convert to UTF8 w/o BOM
	tNixChars = {
	[128] = "€",[129] = "",[130] = "‚",[131] = "?",[132] = "„",[133] = "…",[134] = "†",[135] = "‡",[136] = "?",
	[137] = "‰",[138] = "Š",[139] = "‹",[140] = "S",[141] = "T",[142] = "Ž",[143] = "Z",[144] = "",[145] = "‘",
	[146] = "’",[147] = "“",[148] = "”",[149] = "•",[150] = "–",[151] = "—",[152] = "?",[153] = "™",[154] = "š",
	[155] = "›",[156] = "s",[157] = "t",[158] = "ž",[159] = "z",[160] = " ",[161] = "?",[162] = "?",[163] = "L",
	[164] = "¤",[165] = "A",[166] = "¦",[167] = "§",[168] = "¨",[169] = "©",[170] = "S",[171] = "«",[172] = "¬",
	[173] = "­",[174] = "®",[175] = "Z",[176] = "°",[177] = "±",[178] = "?",[179] = "l",[180] = "´",[181] = "µ",
	[182] = "¶",[183] = "·",[184] = "¸",[185] = "a",[186] = "s",[187] = "»",[188] = "L",[189] = "?",[190] = "l",
	[191] = "z",[192] = "R",[193] = "Á",[194] = "Â",[195] = "A",[196] = "Ä",[197] = "L",[198] = "C",[199] = "Ç",
	[200] = "C",[201] = "É",[202] = "E",[203] = "Ë",[204] = "E",[205] = "Í",[206] = "Î",[207] = "D",[208] = "Ð",
	[209] = "N",[210] = "N",[211] = "Ó",[212] = "Ô",[213] = "O",[214] = "Ö",[215] = "×",[216] = "R",[217] = "U",
	[218] = "Ú",[219] = "U",[220] = "Ü",[221] = "Ý",[222] = "T",[223] = "ß",[224] = "r",[225] = "á",[226] = "â",
	[227] = "a",[228] = "ä",[229] = "l",[230] = "c",[231] = "ç",[232] = "c",[233] = "é",[234] = "e",[235] = "ë",
	[236] = "e",[237] = "í",[238] = "î",[239] = "d",[240] = "d",[241] = "n",[242] = "n",[243] = "ó",[244] = "ô",
	[245] = "o",[246] = "ö",[247] = "÷",[248] = "r",[249] = "u",[250] = "ú",[251] = "u",[252] = "ü",[253] = "ý",
	[254] = "t",[255] = "?",
	}
	if not invert then
		if sText and _OS == "Windows" then
			for k,v in pairs(tWinChars) do
				sText = sText:gsub(k,v)
			end
			sText = sText:gsub("Ã‚(.)","%1")
		elseif sText then
			sText = string.gsub(sText,".",function(c)
				if string.byte(c) >= 128 then
					return tNixChars[string.byte(c)] or c
				else
					return c
				end
			end)
		else
			WriteDebug("Escape error: sText = nil")
			sText = ""
		end
	else
		if sText and _OS == "Windows" then
			for k,v in pairs(tNixChars) do
				sText = sText:gsub(v,k)
			end
--            sText = sText:gsub("Ã‚(.)","%1")      -- dunno if this will work when commented out... don't know how to revert it
		elseif sText then
			tFuncs:Debug("Linux reverse escaping not implemented yet")
		else
			WriteDebug("Escape error: sText = nil")
			sText = ""
		end
	end
--~ 	collectgarbage("collect")
	return sText
end,
--]]