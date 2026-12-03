--[[
This is a simple demo for ImGui 
only available in the Debug build 

]]--

local imgui = require "ImGui"

function onLoop(delta)
    imgui.ShowDemoWindow()
end