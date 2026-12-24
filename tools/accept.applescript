-- Presses Allow in the one dialog macOS shows when tisctl enables an input method. Any other dialog is left alone.
set hits to ""
tell application "System Events"
	if exists process "System Settings" then
		repeat with w in windows of process "System Settings"
			repeat with s in ((sheets of w) & {w})
				try
					set isOurs to false
					repeat with t in static texts of s
						if (value of t) starts with "Allow “tisctl” to enable" then
							set isOurs to true
							set hits to hits & (value of t) & linefeed
						end if
					end repeat
					if isOurs then
						repeat with b in buttons of s
							if (description of b) is "Allow" or (name of b) is "Allow" then
								click b
								return hits & "pressed Allow" & linefeed
							end if
						end repeat
					end if
				on error e
					set hits to hits & "error: " & e & linefeed
				end try
			end repeat
		end repeat
	end if
end tell
return hits & "nothing pressed" & linefeed
