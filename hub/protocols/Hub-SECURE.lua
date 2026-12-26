--// $Id: Hub-SECURE.lua 1285 2012-03-06 21:36:17Z en_dator $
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

tHubFiles["Hub-SECURE.lua"] = {
	["sRev"] = "$Rev: 1285 $",
	["bRestart"] = false,
	["sPath"] = "./protocols/Hub-SECURE.lua",
	}

SecureSocket = function(client, sid)
	local pref = "[TLS] SID: "..sid.." IP: "..client.sIP.." <> "
	local err = ""

	local wrapped
	wrapped, err = ssl.wrap(client.xSocket, tGlobals.SecureSocketContext)
	if wrapped then
		client.xSocket = wrapped
		--// Non-blocking: the handshake, receive and send return "wantread"/"wantwrite" instead of waiting,
		--// so a client that stops in the middle of a handshake can't hold up the hub
		client.xSocket:settimeout(0)
		return true, client
	else
		tLogs.Errors.SSLWrap = tLogs.Errors.SSLWrap + 1
		tFuncs:Debug(pref.."TLS wrapping failed: "..tostring(err), nil, -1)
		client.xSocket:close()
		return false, client
	end
end

	-- // try and init this once instead of reloading it each time
SecureSocketInit = function()
	if not ssl then
		return false, "TLS support is not available in this build ("..tostring(tGlobals.sTLSError)..")"
	end

	local params = {
		mode = "server",
		protocol = "any",		--// TLS 1.2 and 1.3, older versions are switched off below
		key = _CERTDIR.."key.pem",
		certificate = _CERTDIR.."cert.pem",
		verify = {"none"},		--// clients don't send certificates; ADC clients can check the hub's keyprint instead
		options = {"all", "no_sslv2", "no_sslv3", "no_tlsv1", "no_tlsv1_1", "no_compression", "no_renegotiation", "cipher_server_preference"},
	}

	local ctx, err = ssl.newcontext(params)
	if not ctx then
		tFuncs:Debug("Error creating secure socket context: "..tostring(err), nil, -1)
		return false, err
	end
	tGlobals.SecureSocketContext = ctx

	--// Keyprint of the certificate, for adcs://host:port/?kp=SHA256/<keyprint>
	tGlobals.sTLSKeyprint = SecureKeyprint()
	if tGlobals.sTLSKeyprint then
		tFuncs:Debug("TLS certificate loaded, keyprint: SHA256/"..tGlobals.sTLSKeyprint, nil, -1)
	end
	return true
end

	-- // SHA256 of the certificate in base32, as ADC clients expect it in the KP parameter
SecureKeyprint = function()
	local f = io.open(_CERTDIR.."cert.pem", "r")
	if not f then return false end
	local pem = f:read("*a")
	f:close()
	local ok, cert = pcall(ssl.loadcertificate, pem)
	if not ok or not cert then return false end
	local hex = cert:digest("sha256")
	if not hex then return false end
	local raw = hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
	return (dc.EncodetoBase32(raw):gsub("=", ""))
end
