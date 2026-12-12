local v_u_1 = game:GetService("Players")
local v2 = game:GetService("ReplicatedStorage")
local v_u_3 = v_u_1.LocalPlayer
local v4 = v_u_3:WaitForChild("PlayerGui")
local v_u_5 = v2:WaitForChild("Rojek"):WaitForChild("Remotes")
local v6 = v_u_5:WaitForChild("StateSync")
local v7 = v_u_5:WaitForChild("Notification")
local v8 = v_u_5:WaitForChild("ChatUpdate")
local v9 = v_u_5:WaitForChild("RouteUpdate")
local v_u_10 = v_u_5:WaitForChild("GetInitialState")
local v_u_11 = require(script.Parent:WaitForChild("NotificationController"))
local v_u_12 = require(script.Parent:WaitForChild("MapController"))
local v_u_13 = require(script.Parent:WaitForChild("NavigationController"))
local v_u_14 = require(script.Parent:WaitForChild("VehicleInputController"))
local v_u_15 = require(script.Parent:WaitForChild("PhoneController"))
local v_u_16 = require(script.Parent:WaitForChild("AppController"))
local v_u_17 = require(script.Parent:WaitForChild("HudController"))
local v_u_18 = require(script.Parent:WaitForChild("PanelsController"))
local v19 = require(script.Parent:WaitForChild("UITheme"))
local v20 = require(script.Parent:WaitForChild("RiderAnimator"))
local v21 = require(script.Parent:WaitForChild("PassengerAnimator"))
local v22 = require(script.Parent:WaitForChild("HandoverAnimator"))
local v23 = require(script.Parent:WaitForChild("OfferPopupController"))
local v24 = require(script.Parent:WaitForChild("OrderWaitController"))
local v25 = require(script.Parent:WaitForChild("FirstPersonController"))
local v_u_26 = require(script.Parent:WaitForChild("GarageController"))
local v27 = require(script.Parent:WaitForChild("TrafficController"))
local v28 = require(script.Parent:WaitForChild("RagdollController"))
local v29 = require(script.Parent:WaitForChild("OrderStatusController"))
local v30 = require(script.Parent:WaitForChild("CareerPanel"))
local v31 = require(script.Parent:WaitForChild("ShopPanel"))
local v32 = require(script.Parent:WaitForChild("ProfilePanel"))
local v33 = require(script.Parent:WaitForChild("MissionsPanel"))
local v34 = require(script.Parent:WaitForChild("GangPanel"))
local v35 = require(script.Parent:WaitForChild("NongkrongController"))
require(script.Parent:WaitForChild("PhotoController"))
local v36 = require(script.Parent:WaitForChild("RideFeelController"))
local v_u_37 = require(script.Parent:WaitForChild("CustomerToastController"))
local v_u_38 = require(script.Parent:WaitForChild("CustomerChatController"))
local v39 = require(script.Parent:WaitForChild("PickupPointController"))
local v_u_40 = require(script.Parent:WaitForChild("SoundController"))
local v_u_41 = require(script.Parent:WaitForChild("LangController"))
v_u_41.Init()
local v_u_42 = v4:WaitForChild("RojekGui", 4)
if v_u_42 then
	v_u_42.ResetOnSpawn = false
else
	v_u_42 = Instance.new("ScreenGui")
	v_u_42.Name = "RojekGui"
	v_u_42.ResetOnSpawn = false
	v_u_42.IgnoreGuiInset = false
	v_u_42.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	v_u_42.Parent = v4
end
for _, v43 in ipairs(v4:GetChildren()) do
	if v43.Name ~= "RojekGui" or v43 == v_u_42 then
		continue
	end
	v43:Destroy()
end
v4.ChildAdded:Connect(function(p_u_44)
	-- upvalues: (ref) v_u_42
	if p_u_44.Name == "RojekGui" and p_u_44 ~= v_u_42 then
		task.defer(function()
			-- upvalues: (copy) p_u_44
			p_u_44:Destroy()
		end)
	end
end)
v19.ApplyFontPass(v_u_42)
v19.ApplyStylePass(v_u_42)
require(script.Parent:WaitForChild("PromptUI")).Init()
local v45 = game:GetService("ProximityPromptService")
local function v50(p46) -- name: fuelHold
	if p46.Name == "RefuelPrompt" then
		local v47 = game:GetService("Players").LocalPlayer.Character
		if v47 then
			v47 = v47:FindFirstChildOfClass("Humanoid")
		end
		if v47 then
			v47 = v47.SeatPart
		end
		if v47 then
			v47 = v47.Parent
		end
		local v48
		if v47 then
			v48 = v47:GetAttribute("Fuel")
		else
			v48 = nil
		end
		local v49 = 100 - (tonumber(v48) or 100)
		p46.HoldDuration = math.clamp(v49, 0, 100) * 3.6 / 100 + 0.4
	end
end
v45.PromptShown:Connect(v50)
v45.PromptButtonHoldBegan:Connect(v50)
v_u_42.Enabled = false
function v_u_40.GetSettings()
	-- upvalues: (copy) v_u_16
	local v51 = v_u_16.Profile
	if v51 then
		v51 = v_u_16.Profile.Settings
	end
	return v51
end
local function v54() -- name: liveSettings
	-- upvalues: (copy) v_u_18, (copy) v_u_16
	local v52 = v_u_18.CurrentSnapshot
	local v53 = not (v52 and (v52.Profile and v52.Profile.Settings)) and v_u_16.Profile
	if v53 then
		v53 = v_u_16.Profile.Settings
	end
	return v53
end
require(script.Parent:WaitForChild("RadioController")).GetSettings = v54
local v_u_55 = {}
local v56 = game:GetService("RunService")
local v_u_57 = {}
local v_u_58 = {}
local v_u_59 = {}
local function v_u_63(p60) -- name: shimmerFor
	-- upvalues: (copy) v_u_55
	local v61 = p60:ToHex()
	if not v_u_55[v61] then
		local v62 = p60:Lerp(Color3.new(1, 1, 1), 0.45)
		v_u_55[v61] = ColorSequence.new({
			ColorSequenceKeypoint.new(0, p60),
			ColorSequenceKeypoint.new(0.42, p60),
			ColorSequenceKeypoint.new(0.5, v62),
			ColorSequenceKeypoint.new(0.58, p60),
			ColorSequenceKeypoint.new(1, p60)
		})
	end
	return v_u_55[v61]
end
for v64 = 1, 45 do
	local v65 = {}
	for v66 = 0, 8 do
		v65[v66 + 1] = ColorSequenceKeypoint.new(v66 / 8, Color3.fromHSV((v66 / 8 - v64 / 45) % 1, 0.28, 0.95))
	end
	v_u_57[v64] = ColorSequence.new(v65)
end
local v_u_67 = 0
local v_u_68 = 0
v56.Heartbeat:Connect(function(p69)
	-- upvalues: (ref) v_u_68, (ref) v_u_67, (copy) v_u_58, (copy) v_u_59, (copy) v_u_1, (copy) v_u_63, (copy) v_u_57
	v_u_68 = v_u_68 + p69
	if v_u_68 < 0.03333333333333333 then
		return
	else
		v_u_68 = 0
		local v70 = os.clock()
		if v_u_67 <= v70 then
			v_u_67 = v70 + 0.5
			local v71 = v_u_58
			table.clear(v71)
			local v72 = v_u_59
			table.clear(v72)
			for _, v73 in ipairs(v_u_1:GetPlayers()) do
				local v74 = v73.Character
				if v74 then
					v74 = v73.Character:FindFirstChild("Head")
				end
				if v74 then
					v74 = v74:FindFirstChild("RojekOverhead")
				end
				if not (v74 and v74.Enabled) then
					continue
				end
				local v75 = v74:FindFirstChild("Status")
				local v76
				if v75 then
					v76 = v75:GetAttribute("LevelStyle")
				else
					v76 = v75
				end
				local v77
				if v75 then
					v77 = v75:FindFirstChild("Shimmer")
				else
					v77 = v75
				end
				if v77 and v76 == nil then
					v77:Destroy()
				elseif v76 == "Rainbow" then
					if not v77 then
						v77 = Instance.new("UIGradient")
						v77.Name = "Shimmer"
						v77.Parent = v75
					end
					v77.Offset = Vector2.zero
					v77:SetAttribute("Base", nil)
					local v78 = v_u_59
					table.insert(v78, v77)
				end
				for _, v79 in ipairs(v76 == "Shine" and { "Donator", "Vip", "Status" } or { "Donator", "Vip" }) do
					local v80 = v74:FindFirstChild(v79, true)
					local v81 = v80 and (v80.Parent ~= v74 and v80.Parent:IsA("GuiObject"))
					if v81 then
						v81 = v80.Parent.Visible
					end
					if not (v80 and (v80:IsA("TextLabel") and (v80.Visible and v81))) then
						continue
					end
					local v82 = v80:FindFirstChild("Shimmer")
					if not v82 then
						v80.TextColor3 = Color3.new(1, 1, 1)
						v82 = Instance.new("UIGradient")
						v82.Name = "Shimmer"
						v82.Rotation = 20
						v82.Parent = v80
					end
					local v83 = v80:GetAttribute("RoleColor")
					if typeof(v83) ~= "Color3" then
						v83 = Color3.fromRGB(222, 190, 112)
					end
					if v82:GetAttribute("Base") ~= v83 then
						v82:SetAttribute("Base", v83)
						v82.Color = v_u_63(v83)
					end
					local v84 = v_u_58
					table.insert(v84, v82)
				end
			end
		end
		if #v_u_59 > 0 then
			local v85 = v_u_57
			local v86 = v70 % 6 / 6 * 45
			local v87 = v85[math.floor(v86) + 1]
			for _, v88 in ipairs(v_u_59) do
				if not v88.Parent then
					continue
				end
				v88.Color = v87
			end
		end
		if #v_u_58 ~= 0 then
			local v89 = v70 % 1.8 / 1.8
			local v90 = Vector2.new(-1.2 + 2.4 * v89, 0)
			for _, v91 in ipairs(v_u_58) do
				if not v91.Parent then
					continue
				end
				v91.Offset = v90
			end
		end
	end
end)
task.spawn(function()
	local v_u_92 = {}
	local v93 = workspace:WaitForChild("RojekRuntime", 60)
	if v93 then
		local function v95(p94) -- name: watch
			-- upvalues: (copy) v_u_92
			if p94:IsA("BillboardGui") and p94.Name == "NpcArrow" then
				v_u_92[p94] = true
			end
		end
		for _, v96 in ipairs(v93:GetDescendants()) do
			if not v96:IsA("BillboardGui") or v96.Name ~= "NpcArrow" then
				continue
			end
			v_u_92[v96] = true
		end
		v93.DescendantAdded:Connect(v95)
		local v97 = game:GetService("RunService")
		local v_u_98 = 0
		v97.Heartbeat:Connect(function(p99)
			-- upvalues: (ref) v_u_98, (copy) v_u_92
			v_u_98 = v_u_98 + p99
			if v_u_98 >= 0.03333333333333333 then
				v_u_98 = 0
				local v100 = workspace.CurrentCamera
				if v100 then
					v100 = v100.CFrame.Position
				end
				local v101 = os.clock() * 3
				local v102 = math.sin(v101) * 0.25
				for v103 in pairs(v_u_92) do
					local v104 = v103.Parent
					if v104 then
						local v105 = v103.Adornee or v104
						local v106
						if v105:IsA("BasePart") then
							v106 = v105.Position
						elseif v105:IsA("Attachment") then
							v106 = v105.WorldPosition
						elseif v105:IsA("Model") then
							v106 = v105:GetPivot().Position
						else
							v106 = nil
						end
						if v100 and v106 then
							local v107 = v106 - v100
							if v107.X * v107.X + v107.Y * v107.Y + v107.Z * v107.Z > 8100 then
								continue
							end
							local v108 = v102 + 2
							v103.StudsOffset = Vector3.new(0, v108, 0)
						else
							local v109 = v102 + 2
							v103.StudsOffset = Vector3.new(0, v109, 0)
						end
					else
						v_u_92[v103] = nil
					end
				end
			end
		end)
	end
end)
task.spawn(function()
	-- upvalues: (copy) v_u_18, (copy) v_u_16, (copy) v_u_1, (copy) v_u_3
	local function v_u_119() -- name: syncOverheads
		-- upvalues: (ref) v_u_18, (ref) v_u_16, (ref) v_u_1, (ref) v_u_3
		local v110 = workspace.CurrentCamera
		local v111
		if v110 == nil then
			v111 = false
		else
			v111 = v110.CameraType == Enum.CameraType.Scriptable
		end
		local v112 = v_u_18.CurrentSnapshot
		local v113 = not (v112 and (v112.Profile and v112.Profile.Settings)) and v_u_16.Profile
		if v113 then
			v113 = v_u_16.Profile.Settings
		end
		local v114 = not v111
		if v114 then
			if v113 then
				v113 = v113.ShowOverheads == false
			end
			v114 = not v113
		end
		for _, v115 in ipairs(v_u_1:GetPlayers()) do
			local v116 = v115.Character
			if v116 then
				v116 = v115.Character:FindFirstChild("Head")
			end
			if v116 then
				v116 = v116:FindFirstChild("RojekOverhead")
			end
			if not v116 then
				continue
			end
			local v117
			if v114 then
				local v118
				if v115 == v_u_3 then
					v118 = v_u_3:GetAttribute("InMenu")
				else
					v118 = false
				end
				v117 = not v118
			else
				v117 = v114
			end
			if v116.Enabled == v117 then
				continue
			end
			v116.Enabled = v117
		end
	end
	local v_u_120 = nil
	local function v122() -- name: watchCamera
		-- upvalues: (ref) v_u_120, (copy) v_u_119
		if v_u_120 then
			v_u_120:Disconnect()
			v_u_120 = nil
		end
		local v121 = workspace.CurrentCamera
		if v121 then
			v_u_120 = v121:GetPropertyChangedSignal("CameraType"):Connect(v_u_119)
		end
		v_u_119()
	end
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(v122)
	if v_u_120 then
		v_u_120:Disconnect()
		v_u_120 = nil
	end
	local v123 = workspace.CurrentCamera
	if v123 then
		v_u_120 = v123:GetPropertyChangedSignal("CameraType"):Connect(v_u_119)
	end
	v_u_119()
	while true do
		v_u_119()
		task.wait(0.25)
	end
end)
local v_u_124 = require(script.Parent:WaitForChild("ImpactFxController"))
function v_u_16.OnStateChanged(p125, p126)
	-- upvalues: (copy) v_u_16, (copy) v_u_14, (copy) v_u_15, (copy) v_u_40, (copy) v_u_124
	local v127 = v_u_16.Profile
	if v127 then
		v127 = v_u_16.Profile.Settings
	end
	local v128 = v_u_14.SetMotorSteeringSlider
	local v129
	if v127 == nil then
		v129 = false
	else
		v129 = v127.MotorSteerSlider == true
	end
	v128(v129)
	v_u_15.SetHomeBalance(p126.Balance)
	v_u_40.OnState(p125, p126)
	if p125.Level and (p126.Level and p126.Level > p125.Level) then
		v_u_124.LevelUp(p126.Level)
	end
end
v_u_40.WatchButtons(v4)
v20.Init()
v21.Init()
v27.Init()
require(script.Parent:WaitForChild("WeatherController")).Init()
local v130 = require(script.Parent:WaitForChild("AmbienceController"))
v130.GetSettings = v54
v130.Init()
v_u_124.Init(v_u_42)
require(script.Parent:WaitForChild("NpcGazeController")).Init()
require(script.Parent:WaitForChild("OnFootAnimController")).Init()
require(script.Parent:WaitForChild("PuddleController")).Init()
require(script.Parent:WaitForChild("CameraSmoothController")).Init()
require(script.Parent:WaitForChild("PedestrianController")).Init()
require(script.Parent:WaitForChild("ExhaustController")).Init()
require(script.Parent:WaitForChild("NpcGhostController")).Init()
require(script.Parent:WaitForChild("DashboardNeedleController")).Init()
require(script.Parent:WaitForChild("DashboardScreenController")).Init()
v28.Init()
v22.Init()
require(script.Parent:WaitForChild("StreetLifeController")).Init(v_u_42, {
	["AppController"] = v_u_16,
	["NotificationController"] = v_u_11,
	["VehicleInputController"] = v_u_14
})
require(script.Parent:WaitForChild("EmoteController")).Init(v_u_42)
require(script.Parent:WaitForChild("TopbarEmoteController")).Init()
require(script.Parent:WaitForChild("VisorController")).Init(v54)
require(script.Parent:WaitForChild("HelmetFxController")).Init()
v_u_11.Init(v_u_42)
require(script.Parent:WaitForChild("RestartCompensationController")).Init(v_u_42)
require(script.Parent:WaitForChild("AdminGiftController")).Init(v_u_42)
v_u_13.Init(v_u_42)
v_u_14.Init(v_u_42, v_u_11)
v_u_15.Init(v_u_42)
v_u_17.OnRouteDistance = v_u_14.SetRouteDistance
function v_u_17.OnRepairNeeded(p131)
	-- upvalues: (copy) v_u_11
	local v132 = game:GetService("Players").LocalPlayer:GetAttribute("FixEverywhere") == true and "Motor rusak! Tekan tombol kunci merah untuk perbaiki di tempat." or (p131 and "Motor rusak! Isi bensin dulu, lalu ikuti rute ke bengkel." or "Motor rusak! Maksimal 40 km/j. Ikuti rute kuning ke Bengkel Jaya Motor.")
	v_u_11.ShowToast(v132, "warning")
end
v_u_17.Init(v_u_42, function(p133)
	-- upvalues: (copy) v_u_18
	v_u_18.OpenPanel(p133)
end)
local v134 = require(script.Parent:WaitForChild("FeedbackController"))
v134.Init()
v_u_17.OnFeedback = v134.Open
v_u_18.Init(v_u_42, {
	["NotificationController"] = v_u_11,
	["NavigationController"] = v_u_13,
	["HudController"] = v_u_17,
	["OnStateReceived"] = function(p135) -- name: OnStateReceived
		-- upvalues: (copy) v_u_41, (copy) v_u_16
		local v136 = type(p135) == "table" and p135.Profile
		if v136 then
			v136 = p135.Profile.Settings
		end
		if v136 then
			v136 = v136.Language
		end
		if type(v136) == "string" and v136 ~= v_u_41.Setting then
			v_u_41.Set(v136)
		end
		v_u_16.ApplyServerState(p135)
	end
})
function v_u_15.OnPhoneVisibilityChanged(p137)
	-- upvalues: (copy) v_u_16, (copy) v_u_15, (copy) v_u_13, (copy) v_u_38, (copy) v_u_40
	if p137 and v_u_16.CurrentOrder then
		v_u_15.ShowApp("Rojek")
	end
	v_u_13.SetPhoneOpen(p137)
	v_u_38.OnChatVisibilityChanged()
	v_u_40.Play("Phone")
end
v_u_16.Init({
	["Container"] = v_u_15.DriverAppContainer,
	["PhoneController"] = v_u_15,
	["MapController"] = v_u_12,
	["NavigationController"] = v_u_13,
	["NotificationController"] = v_u_11,
	["HudController"] = v_u_17,
	["PanelsController"] = v_u_18
})
v_u_37.Init(v_u_42, v_u_15.PhonePanel)
v_u_38.Init({
	["AppController"] = v_u_16,
	["PhoneController"] = v_u_15,
	["CustomerToastController"] = v_u_37
})
v_u_16.OnOrderState = v_u_38.OnOrderState
v39.Init(v_u_16)
v24.Init(v_u_42, v_u_16)
v29.Init(v_u_42, v_u_16)
v36.Init(v_u_42, v_u_14)
require(script.Parent:WaitForChild("MotorFxController")).Init(v_u_14)
task.spawn(function()
	-- upvalues: (copy) v_u_17, (copy) v_u_12
	local function v_u_140(p138) -- name: pulseFor
		if not (p138 and p138:IsA("GuiObject")) then
			return nil
		end
		local v139 = p138:FindFirstChild("Pulse")
		if not (v139 or p138:FindFirstChildOfClass("UIScale")) then
			v139 = Instance.new("UIScale")
			v139.Name = "Pulse"
			v139.Parent = p138
		end
		return v139
	end
	local v_u_141 = 0
	game:GetService("RunService").Heartbeat:Connect(function(p142)
		-- upvalues: (ref) v_u_141, (ref) v_u_17, (copy) v_u_140, (ref) v_u_12
		v_u_141 = v_u_141 + p142
		if v_u_141 >= 0.03333333333333333 then
			v_u_141 = 0
			local v143 = os.clock() * 4.5
			local v144 = (math.sin(v143) * 0.5 + 0.5) * 0.16 + 1
			local v145 = v_u_17.Map
			if v145 then
				local v146 = v145.PickupMarker
				local v147 = v146 and v146.Visible and v_u_140(v146)
				if v147 then
					v147.Scale = v144
				end
				local v148 = v145.DropoffMarker
				local v149 = v148 and v148.Visible and v_u_140(v148)
				if v149 then
					v149.Scale = v144
				end
			end
			local v150 = v_u_12.PickupMarker
			local v151 = v150 and v150.Visible and v_u_140(v150)
			if v151 then
				v151.Scale = v144
			end
			local v152 = v_u_12.DropoffMarker
			local v153 = v152 and (v152.Visible and v_u_140(v152))
			if v153 then
				v153.Scale = v144
			end
		end
	end)
end)
v25.Init(v_u_42, v_u_15)
v_u_26.Init({
	["MainGui"] = v_u_42,
	["NotificationController"] = v_u_11,
	["OnStateReceived"] = v_u_16.ApplyServerState,
	["PanelsController"] = v_u_18
})
v_u_18.OnOpenGarage = v_u_26.Open
v_u_18.OnOpenMystery = v_u_26.OpenMystery
require(script.Parent:WaitForChild("IdleMotorCameraController")).Init(v_u_42, function()
	-- upvalues: (copy) v_u_3, (copy) v_u_15, (copy) v_u_26, (copy) v_u_18
	return v_u_3:GetAttribute("InMenu") == true and true or (v_u_15.IsOpen or v_u_26.IsOpen or (v_u_18.ActivePanelId ~= nil and true or game:GetService("UserInputService"):GetFocusedTextBox() ~= nil))
end)
task.spawn(function()
	-- upvalues: (copy) v_u_5, (copy) v_u_15, (copy) v_u_18
	local v154 = v_u_5:WaitForChild("OpenPanel", 30)
	if v154 then
		v154.OnClientEvent:Connect(function(p155)
			-- upvalues: (ref) v_u_15, (ref) v_u_18
			if type(p155) == "string" then
				v_u_15.ClosePhone()
				v_u_18.OpenPanel(p155)
			end
		end)
	end
end)
v30.Init(v_u_18)
v31.Init(v_u_18)
v32.Init(v_u_18)
v33.Init(v_u_18)
v34.Init(v_u_18)
require(script.Parent:WaitForChild("BonusPanel")).Init(v_u_18)
local v_u_156 = false
local v_u_157 = nil
local function v158() -- name: tryInitAdmin
	-- upvalues: (ref) v_u_156, (copy) v_u_3, (ref) v_u_157, (copy) v_u_18, (ref) v_u_42
	if not v_u_156 and v_u_3:GetAttribute("RojekAdmin") == true then
		v_u_156 = true
		if v_u_157 then
			v_u_157:Disconnect()
			v_u_157 = nil
		end
		require(script.Parent:WaitForChild("AdminPanel")).Init(v_u_18, v_u_42)
	end
end
v_u_157 = v_u_3:GetAttributeChangedSignal("RojekAdmin"):Connect(v158)
v158()
v_u_18.LinkTabs({
	{
		["Id"] = "Missions",
		["Label"] = "Misi Harian"
	},
	{
		["Id"] = "Bonus",
		["Label"] = "Bonus"
	}
})
v_u_18.LinkTabs({
	{
		["Id"] = "Profile",
		["Label"] = "Profil"
	},
	{
		["Id"] = "Career",
		["Label"] = "Karier"
	}
})
v_u_15.RegisterApp("Rojek", {
	["Name"] = "Rojek",
	["Icon"] = "scooter",
	["Tint"] = nil,
	["IconColor"] = nil,
	["TextColor"] = nil,
	["Order"] = 10,
	["Frame"] = nil,
	["OnHomeTap"] = nil,
	["Tint"] = Color3.fromRGB(226, 245, 232),
	["IconColor"] = Color3.fromRGB(22, 163, 74),
	["TextColor"] = Color3.fromRGB(21, 128, 61),
	["Frame"] = v_u_15.DriverAppContainer,
	["OnHomeTap"] = function() -- name: OnHomeTap
		-- upvalues: (copy) v_u_16
		v_u_16.SelectWorkTab("Dashboard")
	end
})
task.spawn(function()
	-- upvalues: (copy) v_u_15, (copy) v_u_16, (copy) v_u_11
	require(script.Parent:WaitForChild("OrderDuoController")).Init(v_u_15, v_u_16, v_u_11)
end)
require(script.Parent:WaitForChild("CityExchangeController")).Init(v_u_15, v_u_11)
require(script.Parent:WaitForChild("RoBoxController")).Init(v_u_42, v_u_15, v_u_16)
require(script.Parent:WaitForChild("RedeemCodeController")).Init(v_u_15)
require(script.Parent:WaitForChild("DompetController")).Init(v_u_15)
require(script.Parent:WaitForChild("RoRealController")).Init(v_u_15, function(p159, p160)
	-- upvalues: (copy) v_u_11, (copy) v_u_40
	v_u_11.ShowToast(p159, p160)
	v_u_40.OnToast(p159, p160)
end)
require(script.Parent:WaitForChild("FreecamController")).Init(v_u_15, function(p161, p162)
	-- upvalues: (copy) v_u_11, (copy) v_u_40
	v_u_11.ShowToast(p161, p162)
	v_u_40.OnToast(p161, p162)
end)
require(script.Parent:WaitForChild("PlayerRideController")).Init(v_u_15, function(p163, p164)
	-- upvalues: (copy) v_u_11, (copy) v_u_40
	v_u_11.ShowToast(p163, p164)
	v_u_40.OnToast(p163, p164)
end)
local v_u_165 = "ShopMoney"
function v_u_15.OnTopUp()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_165
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_165)
end
function v_u_15.OnSpawnMotor()
	-- upvalues: (copy) v_u_16
	v_u_16.InvokeAction("SpawnMotor", {})
end
v_u_15.AddShortcut("OrderBarang", {
	["Name"] = "Order Barang",
	["Icon"] = "package",
	["Tint"] = nil,
	["IconColor"] = nil,
	["OnClick"] = nil,
	["Tint"] = Color3.fromRGB(227, 245, 232),
	["IconColor"] = Color3.fromRGB(24, 138, 74),
	["OnClick"] = function() -- name: OnClick
		-- upvalues: (copy) v_u_16, (copy) v_u_15
		v_u_16.SelectWorkTab("RoBox")
		v_u_15.ShowApp("Rojek")
	end
})
local v166 = v_u_15.AddShortcut
local v167 = {
	["Name"] = "Peringkat",
	["Icon"] = "trophy",
	["Order"] = 70,
	["OnClick"] = nil
}
local v_u_168 = "Career"
function v167.OnClick()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_168
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_168)
end
v166("Peringkat", v167)
local v169 = v_u_15.AddShortcut
local v170 = {
	["Name"] = "Crew",
	["Icon"] = "users",
	["Order"] = 80,
	["OnClick"] = nil
}
local v_u_171 = "Gang"
function v170.OnClick()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_171
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_171)
end
v169("Crew", v170)
local v172 = v_u_15.AddShortcut
local v173 = {
	["Name"] = "Pengaturan",
	["Icon"] = "settings",
	["Order"] = 90,
	["OnClick"] = nil
}
local v_u_174 = "Settings"
function v173.OnClick()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_174
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_174)
end
v172("Pengaturan", v173)
local v175 = require(script.Parent.PhoneKit)
local v176 = v175.Page(v_u_15.ScreenArea, "Bantuan")
v175.Header(v176, "Bantuan", v_u_15.ShowHome)
local v177 = v175.List(v176)
v175.Note(v177, "Buka Rojek, aktifkan status online, lalu terima order dari HP.")
v175.Note(v177, "Ikuti navigasi ke titik jemput dan antar. Gunakan tombol interaksi untuk menyelesaikan serah terima.")
v175.Button(v177, {
	["Text"] = "Buka Rojek",
	["OnClick"] = nil,
	["OnClick"] = function() -- name: OnClick
		-- upvalues: (copy) v_u_16, (copy) v_u_15
		v_u_16.SelectWorkTab("Dashboard")
		v_u_15.ShowApp("Rojek")
	end
})
v_u_15.RegisterApp("Bantuan", {
	["Name"] = "Bantuan",
	["Icon"] = "info",
	["Frame"] = nil,
	["HiddenFromHome"] = true,
	["Frame"] = v176
})
local v178 = v175.Page(v_u_15.ScreenArea, "Lainnya")
v175.Header(v178, "Lainnya", v_u_15.ShowHome)
local v179 = v175.List(v178)
local v180 = v175.Button
local v181 = {
	["Text"] = "Peta Kota",
	["OnClick"] = nil
}
local v_u_182 = "ToggleCityMap"
function v181.OnClick()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_182
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_182)
end
v180(v179, v181)
local v183 = v175.Button
local v184 = {
	["Text"] = "Garasi",
	["OnClick"] = nil
}
local v_u_185 = "Garage"
function v184.OnClick()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_185
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_185)
end
v183(v179, v184)
local v_u_186 = v175.Button(v179, {
	["Text"] = "Saldo Rojek Exchange",
	["OnClick"] = nil,
	["OnClick"] = function() -- name: OnClick
		-- upvalues: (copy) v_u_15
		v_u_15.ShowApp("CityExchange")
	end
})
v_u_186.Visible = false
v_u_15.RegisterApp("Lainnya", {
	["Name"] = "Lainnya",
	["Icon"] = "briefcase",
	["Frame"] = nil,
	["HiddenFromHome"] = true,
	["OnOpen"] = nil,
	["Frame"] = v178,
	["OnOpen"] = function() -- name: OnOpen
		-- upvalues: (copy) v_u_5, (copy) v_u_186
		local v187 = v_u_5:FindFirstChild("CityExchange")
		if v187 then
			local v188 = v187.InvokeServer
			local v189, v190 = pcall(v188, v187, "Snapshot")
			if v189 then
				if type(v190) == "table" then
					v189 = v190.State
				else
					v189 = false
				end
			end
			if type(v189) == "table" then
				local v191 = v189.Balance > 0
				for _, v192 in ipairs(v189.Stocks) do
					v191 = v191 or v192.Quantity > 0
				end
				v_u_186.Visible = v191
			end
		else
			return
		end
	end
})
require(script.Parent:WaitForChild("DisasterController")).Init({
	["VehicleInputController"] = v_u_14
})
require(script.Parent:WaitForChild("SpeakerController")).Init({
	["Phone"] = v_u_15,
	["Panels"] = v_u_18,
	["GetSettings"] = v54
})
local v_u_193 = "Profile"
function v_u_16.OnOpenWallet()
	-- upvalues: (copy) v_u_15, (copy) v_u_18, (copy) v_u_193
	v_u_15.ClosePhone()
	v_u_18.OpenPanel(v_u_193)
end
function v_u_15.OnBadges()
	-- upvalues: (copy) v_u_15, (copy) v_u_16
	local v194 = v_u_15.Apps.Chat
	if v_u_16.UI.BellDot then
		local v195 = v_u_16.UI.BellDot
		local v196
		if v194 == nil then
			v196 = false
		else
			v196 = v194.Badge > 0
		end
		v195.Visible = v196
	end
end
require(script.Parent:WaitForChild("KoridorTrafficController")).Init()
local v197 = require(script.Parent:WaitForChild("AutoDriveController"))
v197.TrafficSim = require(script.Parent:WaitForChild("TrafficSim"))
v197.Init(v_u_14, v_u_13, v_u_16)
require(script.Parent:WaitForChild("RoBoxAnimator")).Init()
v_u_15.ShowHome()
local v_u_198 = v_u_16.OpenModal
function v_u_16.OpenModal(p199)
	-- upvalues: (copy) v_u_15, (copy) v_u_198
	if p199 then
		v_u_15.ShowApp("Rojek")
	end
	return v_u_198(p199)
end
require(script.Parent:WaitForChild("RewardFxController")).Init(v_u_42, v_u_17, v_u_16, v_u_18)
require(script.Parent:WaitForChild("FirstRideController")).Init(v_u_42, v_u_16, v_u_17)
require(script.Parent:WaitForChild("KonvoiController")).Init(v_u_42)
require(script.Parent:WaitForChild("TutorialController")).Init(v_u_42, v_u_16, v_u_15)
require(script.Parent:WaitForChild("BabehStoryController")).Init(v_u_42)
require(script.Parent:WaitForChild("RaceController")).Init(v_u_42, {
	["App"] = v_u_16,
	["Notification"] = v_u_11,
	["VehicleInput"] = v_u_14
})
require(script.Parent:WaitForChild("OffRouteController")).Init(v_u_42)
require(script.Parent:WaitForChild("RoadGuardController")).Init(v_u_42)
require(script.Parent:WaitForChild("TopStackController")).Init(v_u_42, v_u_11.Container)
require(script.Parent:WaitForChild("HornController")).Init()
function v_u_14.OnHorn()
	local v200 = require(script.Parent:WaitForChild("PedestrianController"))
	if v200.OnHorn then
		v200.OnHorn()
	end
end
function v21.DestinationOf(p201)
	-- upvalues: (copy) v_u_16, (copy) v_u_3
	local v202 = v_u_16.CurrentOrder
	if p201 == v_u_3.UserId and v202 then
		return v202.DropoffPosition
	else
		return nil
	end
end
v35.Init(v_u_42, v_u_18)
require(script.Parent:WaitForChild("DialogueController")).Init()
local v_u_203 = require(script.Parent:WaitForChild("WeatherController"))
local v_u_204 = require(script.Parent:WaitForChild("PedestrianController"))
local v_u_205 = require(script.Parent:WaitForChild("GraphicsOptimizer"))
local v_u_206 = require(script.Parent:WaitForChild("DashboardNeedleController"))
local v_u_207 = require(script.Parent:WaitForChild("DashboardScreenController"))
function v_u_18.OnSnapshot(p208)
	-- upvalues: (copy) v_u_205, (copy) v_u_203, (copy) v_u_204, (copy) v_u_206, (copy) v_u_207, (copy) v_u_26, (copy) v_u_14
	local v209 = p208 and p208.Profile
	if v209 then
		v209 = p208.Profile.Settings
	end
	local v210 = v_u_205.LevelFromSettings(v209)
	local v211 = v210 ~= "High"
	v_u_203.SetGraphicsLevel(v210)
	v_u_204.SetGraphicsLevel(v210)
	v_u_206.SetLowGraphics(v211)
	v_u_207.SetLowGraphics(v211)
	v_u_205.Apply(v210)
	v_u_26.ApplySnapshot(p208)
	local v212 = p208.CurrentOrder
	local v213 = {
		["BawelPelan"] = 1,
		["Nenek"] = 1,
		["Mabuk"] = 2
	}
	local v214
	if v212 == nil then
		v214 = nil
	else
		v214 = p208.JobState ~= "OfferPending" and v213[v212.TraitId] or nil
	end
	v_u_14.SetLimitRequested(v214)
end
v23.Init({
	["AppController"] = v_u_16,
	["PhoneController"] = v_u_15,
	["Container"] = v_u_37.Stack
})
local v215 = v_u_42:FindFirstChild("ClientBridge")
if v215 then
	v215:Destroy()
end
local v216 = Instance.new("BindableFunction")
v216.Name = "ClientBridge"
v216.Parent = v_u_42
function v216.OnInvoke(p217, p218, _)
	-- upvalues: (copy) v_u_15, (copy) v_u_12, (copy) v_u_16, (copy) v_u_124, (copy) v_u_26, (copy) v_u_18, (copy) v_u_13, (copy) v_u_17, (copy) v_u_38, (copy) v_u_37
	if p217 == "OpenPhone" then
		v_u_15.OpenPhone()
		return true
	end
	if p217 == "ClosePhone" then
		v_u_15.ClosePhone()
		return true
	end
	if p217 == "TogglePhone" then
		v_u_15.TogglePhone()
		return true
	end
	if p217 == "ShowEntireRoute" then
		v_u_12.ShowEntireRoute()
		return v_u_12.FollowPlayer
	end
	if p217 == "CenterOnPlayer" then
		v_u_12.CenterOnPlayer()
		return v_u_12.FollowPlayer
	end
	if p217 == "SetZoom" then
		v_u_12.SetZoom(tonumber(p218) or 1.35)
		return v_u_12.Zoom
	end
	if p217 == "OpenModal" then
		v_u_16.OpenModal(p218)
		return true
	end
	if p217 == "ShowPage" then
		v_u_16.ShowPage(p218)
		return true
	end
	if p217 == "PreviewLevelUp" then
		v_u_124.LevelUp(tonumber(p218) or 20)
		return true
	end
	if p217 == "CloseGarage" then
		v_u_26.Close(p218 == true)
		return true
	end
	if p217 == "OpenGameplayPanel" then
		v_u_18.OpenPanel((tostring(p218 or "")))
		return v_u_18.ActivePanelId
	end
	if p217 == "CloseGameplayPanels" then
		v_u_18.CloseAllPanels()
		return true
	end
	if p217 ~= "GetSnapshot" then
		return nil
	end
	local v219 = 0
	for _, v220 in ipairs(v_u_12.RouteSegmentPool) do
		if not v220.Visible then
			continue
		end
		v219 = v219 + 1
	end
	local v221 = {
		["IsPhoneOpen"] = v_u_15.IsOpen,
		["AppContainerVisible"] = v_u_15.DriverAppContainer.Visible
	}
	local v222
	if v_u_15.CameraPill == nil then
		v222 = false
	else
		v222 = v_u_15.CameraPill.Parent ~= nil
	end
	v221.HasPhoneCameraPill = v222
	local v223
	if v_u_15.InnerBezel == nil then
		v223 = false
	else
		v223 = v_u_15.InnerBezel.Parent ~= nil
	end
	v221.HasPhoneInnerBezel = v223
	local v224
	if v_u_15.SignalContainer == nil then
		v224 = false
	else
		v224 = v_u_15.BatteryFrame ~= nil
	end
	v221.HasPhoneSignalAndBattery = v224
	v221.DashboardVisible = v_u_16.UI.DashboardPage.Visible
	v221.OrderAktifVisible = v_u_16.UI.OrderAktifPage.Visible
	v221.RiwayatVisible = v_u_16.UI.RiwayatPage.Visible
	v221.PenawaranModalVisible = v_u_16.UI.PenawaranModal.Visible
	v221.ChatModalVisible = v_u_16.UI.ChatModal.Visible
	v221.CancelModalVisible = v_u_16.UI.CancelModal.Visible
	v221.ReviewModalVisible = v_u_16.UI.ReviewModal.Visible
	v221.CompactHudVisible = v_u_13.HudFrame.Visible
	local v225 = v_u_17.UI.BalanceLabel
	if v225 then
		v225 = v_u_17.UI.BalanceLabel.Text
	end
	v221.HudBalanceText = v225
	local v226 = v_u_17.UI.RankLabel
	if v226 then
		v226 = v_u_17.UI.RankLabel.Text
	end
	v221.HudRankText = v226
	local v227 = v_u_17.UI.LevelLabel
	if v227 then
		v227 = v_u_17.UI.LevelLabel.Text
	end
	v221.HudLevelText = v227
	local v228 = v_u_17.UI.XPLabel
	if v228 then
		v228 = v_u_17.UI.XPLabel.Text
	end
	v221.HudXPText = v228
	local v229 = v_u_17.UI.TargetTitleLabel
	if v229 then
		v229 = v_u_17.UI.TargetTitleLabel.Text
	end
	v221.HudTargetTitle = v229
	local v230 = v_u_17.UI.DailySummaryLabel
	if v230 then
		v230 = v_u_17.UI.DailySummaryLabel.Text
	end
	v221.HudDailySummary = v230
	local v231 = v_u_17.UI.InstructionLabel
	if v231 then
		v231 = v_u_17.UI.InstructionLabel.Text
	end
	v221.HudInstructionText = v231
	local v232 = v_u_17.UI.MinimapContainer
	if v232 then
		v232 = v_u_17.UI.MinimapContainer.Visible
	end
	v221.MinimapVisible = v232
	v221.ActiveGameplayPanel = v_u_18.ActivePanelId
	v221.Availability = v_u_16.Availability
	v221.JobState = v_u_16.JobState
	v221.CurrentOrder = v_u_16.CurrentOrder
	v221.Profile = v_u_16.Profile
	v221.ChatCount = #(v_u_16.ChatMessages or {})
	v221.ChatUnread = v_u_38.Unread
	v221.ToastCount = #v_u_37.Entries
	v221.VisibleRouteSegs = v219
	v221.PickupMarkerVisible = v_u_12.PickupMarker.Visible
	v221.DropoffMarkerVisible = v_u_12.DropoffMarker.Visible
	v221.DriverMarkerVisible = v_u_12.DriverMarker.Visible
	v221.FollowPlayer = v_u_12.FollowPlayer
	v221.MapZoom = v_u_12.Zoom
	return v221
end
v6.OnClientEvent:Connect(function(p233)
	-- upvalues: (copy) v_u_41, (copy) v_u_16
	local v234 = type(p233) == "table" and p233.Profile
	if v234 then
		v234 = p233.Profile.Settings
	end
	if v234 then
		v234 = v234.Language
	end
	if type(v234) == "string" and v234 ~= v_u_41.Setting then
		v_u_41.Set(v234)
	end
	v_u_16.ApplyServerState(p233)
end)
v7.OnClientEvent:Connect(function(p235)
	-- upvalues: (copy) v_u_11, (copy) v_u_40
	if type(p235) == "table" and p235.Message then
		local v236 = v_u_11.ShowToast
		local v237 = p235.Message
		v236(tostring(v237), p235.Kind)
		local v238 = v_u_40.OnToast
		local v239 = p235.Message
		v238(tostring(v239), p235.Kind)
	end
end)
v8.OnClientEvent:Connect(v_u_38.OnChatUpdate)
v9.OnClientEvent:Connect(function(p240)
	-- upvalues: (copy) v_u_12, (copy) v_u_13, (copy) v_u_17
	v_u_12.SetRoute(p240)
	v_u_13.SetRoute(p240)
	v_u_17.SetRoute(p240)
end)
task.spawn(function()
	-- upvalues: (copy) v_u_10, (copy) v_u_41, (copy) v_u_16
	local function v241()
		-- upvalues: (ref) v_u_10
		return v_u_10:InvokeServer()
	end
	local v242, v243 = pcall(v241)
	if v242 and type(v243) == "table" then
		local v244 = type(v243) == "table" and v243.Profile
		if v244 then
			v244 = v243.Profile.Settings
		end
		if v244 then
			v244 = v244.Language
		end
		if type(v244) == "string" and v244 ~= v_u_41.Setting then
			v_u_41.Set(v244)
		end
		v_u_16.ApplyServerState(v243)
	end
end)
require(script.Parent:WaitForChild("KosController")).Init(v_u_42)
task.spawn(require(script.Parent:WaitForChild("BusinessController")).Init, v_u_42)
task.spawn(require(script.Parent:WaitForChild("FishingController")).Init, v_u_42)
require(script.Parent:WaitForChild("RespawnChoiceController")).Init(v_u_42)
require(script.Parent:WaitForChild("SeatController")).Init(v_u_42, v_u_16, v_u_11)
require(script.Parent:WaitForChild("FoodBagController")).Init(v_u_42)
require(script.Parent:WaitForChild("ShopMenuController")).Init({
	["AppController"] = v_u_16,
	["NotificationController"] = v_u_11
})
require(script.Parent:WaitForChild("MotorGuide")).Init()
require(script.Parent:WaitForChild("MainMenuController")).Show({
	["MainGui"] = v_u_42,
	["GarageController"] = v_u_26,
	["PanelsController"] = v_u_18,
	["HudController"] = v_u_17
})