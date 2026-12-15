--// $Id: Hub-BandwidthManager.lua 1285 2012-03-06 21:36:17Z en_dator $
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

tHubFiles["Hub-BandwidthManager.lua"] = {
	["sRev"] = "$Rev: 1285 $",
	["bRestart"] = false,
	["sPath"] = "./core/Hub-BandwidthManager.lua",
	}

 --// Bandwidth manager (can be built after beta)
 
 --// Should keep track of data uploaded for a user in the past x seconds and put messages in queue or discard if limit is reached
 --// Limit can be calculated by dividng the specified total available bandwidth for the hub by the number of users, or it could shape dynamically to allow temporary peaks.
--// Because it will be used for every send-command, it should be quick, so the simpler the better
 
 Bw = {
 
	["Manager"] = function(self, client, sid, msg, bytes, up)
	
--~ 		local usermax = SetMan:Get("bw_user_max_upbytes") or 
--~ 		local usertime = SetMan:Get("bw_user_max_upbytes") or 
		
		return true
	end,
	
}