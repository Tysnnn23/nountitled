--!strict
-- Client side of the transformation: what the players see, hear and press. The server decides, this only shows.
-- Each part starts on its own, so that a failure in one does not stop the others.
task.spawn(function()
	require(script.Controller).start()
end)
task.spawn(function()
	require(script.Input).start()
end)
task.spawn(function()
	require(script.Hud).start()
end)
