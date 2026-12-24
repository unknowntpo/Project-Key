-- Presses the confirming button of the dialog macOS shows when an input method is enabled. Only these processes and names.
set wanted to {"Add", "Allow", "Enable", "OK", "Turn On"}
set hits to ""
tell application "System Events"
	repeat with n in {"System Settings", "UserNotificationCenter", "TextInputMenuAgent", "TextInputSwitcher", "CoreServicesUIAgent"}
		if exists process n then
			repeat with w in windows of process n
				repeat with s in ((sheets of w) & {w})
					try
						repeat with b in buttons of s
							if (name of b) is in wanted then
								set hits to hits & n & ": " & (name of b) & linefeed
								click b
								delay 1
							end if
						end repeat
					end try
				end repeat
			end repeat
		end if
	end repeat
end tell
return hits
