-- Lists every window on screen with its buttons and texts; used to see which consent dialog macOS shows.
set out to ""
tell application "System Events"
	repeat with p in (every process whose visible is true or name is "UserNotificationCenter")
		try
			repeat with w in windows of p
				set out to out & (name of p) & " | window: " & (name of w) & linefeed
				repeat with s in ({w} & (sheets of w))
					try
						repeat with b in buttons of s
							set out to out & "    button: " & (name of b) & " / " & (description of b) & linefeed
						end repeat
						repeat with t in static texts of s
							set out to out & "    text: " & (value of t) & linefeed
						end repeat
					end try
				end repeat
			end repeat
		end try
	end repeat
end tell
return out
