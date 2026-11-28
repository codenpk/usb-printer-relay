-- USB Printer Relay menu bar app: status icon + notifications.
-- Reads a summary from printer-status every couple of seconds.
use AppleScript version "2.7"
use framework "Foundation"
use framework "AppKit"
use scripting additions

property statusItem : missing value
property stateMenuItem : missing value
property jobsMenuItem : missing value
property lastNotifyId : ""
property supportDir : ""
property firstQueue : ""
property doctorPath : ""
property lastKey : ""
property launchedAt : missing value
property seenStates : {}
property daemonSeen : false

on run
	set supportDir to (POSIX path of (path to home folder)) & "Library/Application Support/PrinterRelay/"
	set launchedAt to current application's NSDate's |date|()
	my startRelays()
	set theApp to current application's NSApplication's sharedApplication()
	theApp's setActivationPolicy:(current application's NSApplicationActivationPolicyAccessory)
	
	set statusItem to current application's NSStatusBar's systemStatusBar()'s statusItemWithLength:(current application's NSVariableStatusItemLength)
	set theMenu to current application's NSMenu's alloc()'s initWithTitle:"USB Printer Relay"
	set stateMenuItem to theMenu's addItemWithTitle:"Starting…" action:(missing value) keyEquivalent:""
	set jobsMenuItem to theMenu's addItemWithTitle:"" action:(missing value) keyEquivalent:""
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	set theItem to theMenu's addItemWithTitle:"Check Printer Health…" action:"runDoctor:" keyEquivalent:""
	theItem's setTarget:me
	set theItem to theMenu's addItemWithTitle:"Open Log" action:"openLog:" keyEquivalent:""
	theItem's setTarget:me
	set theItem to theMenu's addItemWithTitle:"Send Test Notification" action:"testNotification:" keyEquivalent:""
	theItem's setTarget:me
	set theItem to theMenu's addItemWithTitle:"Notification Settings…" action:"openNotificationSettings:" keyEquivalent:""
	theItem's setTarget:me
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	set theItem to theMenu's addItemWithTitle:"Hide Menu Bar Icon" action:"hideIcon:" keyEquivalent:""
	theItem's setTarget:me
	theMenu's addItem:(current application's NSMenuItem's separatorItem())
	set theItem to theMenu's addItemWithTitle:"Quit USB Printer Relay…" action:"quitAll:" keyEquivalent:""
	theItem's setTarget:me
	statusItem's setMenu:theMenu
	my setIcon:"printer" tip:"USB Printer Relay" title:""
	my tick()
	my firstRunGuide()
end run

on idle
	my tick()
	return 5
end idle

on tick()
	try
		set out to do shell script quoted form of (supportDir & "printer-status")
	on error
		return
	end try
	set overall to "none"
	set queueLines to {}
	set totalJobs to 0
	set sawDaemon to false
	set AppleScript's text item delimiters to "|"
	repeat with ln in paragraphs of out
		set parts to text items of (ln as text)
		if (count of parts) > 1 then
			set k to item 1 of parts
			if k is "overall" then
				set overall to item 2 of parts
			else if k is "doctor" then
				set doctorPath to item 2 of parts
			else if k is "queue1" then
				set firstQueue to item 2 of parts
			else if k is "queue" and (count of parts) > 4 then
				set stateText to item 3 of parts
				if (count of parts) > 5 and (item 6 of parts) is "daemon" then
					set sawDaemon to true
					my watchAlwaysOn(item 2 of parts, stateText, item 5 of parts)
				end if
				set lineText to item 5 of parts
				if stateText is "online" then
					set lineText to lineText & " — Ready"
				else if stateText is "offline" then
					set lineText to lineText & " — OFFLINE: check the USB cable and power"
				else
					set lineText to lineText & " — relay not responding"
				end if
				set end of queueLines to lineText
				try
					set totalJobs to totalJobs + (item 4 of parts as integer)
				end try
			else if k is "notify" and (count of parts) > 3 then
				if (item 2 of parts) is not lastNotifyId then
					set lastNotifyId to item 2 of parts
					try
						display notification (item 4 of parts) with title (item 3 of parts)
						my logLine("posted " & (item 2 of parts))
					on error errText
						my logLine("notification error: " & errText)
					end try
				end if
			end if
		end if
	end repeat
	set AppleScript's text item delimiters to ""
	set daemonSeen to sawDaemon
	
	if overall is "none" then
		-- No relay is running. Allow a short grace period right after launch (the relay is
		-- starting); after that the icon has nothing to show, so remove it by quitting.
		if (-(launchedAt's timeIntervalSinceNow()) as real) > 25 then quit
		return
	end if
	
	set AppleScript's text item delimiters to linefeed
	stateMenuItem's setTitle:(queueLines as text)
	set AppleScript's text item delimiters to ""
	if totalJobs is 0 then
		jobsMenuItem's setTitle:"No jobs waiting"
	else if totalJobs is 1 then
		jobsMenuItem's setTitle:"1 job waiting"
	else
		jobsMenuItem's setTitle:((totalJobs as text) & " jobs waiting")
	end if
	
	-- redraw only when something changed
	set theKey to overall & "|" & (queueLines as text)
	if theKey is not lastKey then
		set lastKey to theKey
		if overall is "online" then
			my setIcon:"printer" tip:"USB Printer Relay: USB printer ready" title:""
		else if overall is "offline" then
			my setIcon:"exclamationmark.triangle.fill" tip:"USB Printer Relay: USB printer not connected" title:" Offline"
		else
			my setIcon:"exclamationmark.triangle.fill" tip:"USB Printer Relay: not responding" title:" !"
		end if
	end if
	-- hide/show preference, read natively (no extra process)
	set defs to current application's NSUserDefaults's standardUserDefaults()
	defs's synchronize()
	statusItem's setVisible:(not ((defs's boolForKey:"hidden") as boolean))
end tick

on setIcon:symbolName tip:tipText title:titleText
	set img to current application's NSImage's imageWithSystemSymbolName:symbolName accessibilityDescription:tipText
	if img is not missing value then img's setTemplate:true
	statusItem's button()'s setImage:img
	statusItem's button()'s setTitle:titleText
	statusItem's button()'s setToolTip:tipText
	-- record what is shown (only runs when the state changes), so it can be checked without a screenshot
	if img is missing value then
		set imgOk to "no-symbol"
	else
		set imgOk to "symbol-ok"
	end if
	try
		do shell script "printf '%s|%s|%s\\n' " & quoted form of symbolName & " " & quoted form of titleText & " " & quoted form of imgOk & " > " & quoted form of (supportDir & "icon-state.txt")
	end try
end setIcon:tip:title:

on runDoctor:sender
	set cmdFile to supportDir & "health-check.command"
	set body to "#!/bin/bash" & linefeed & "clear" & linefeed & quoted form of doctorPath & linefeed & "echo" & linefeed & "read -n 1 -s -r -p 'Press any key to close.'" & linefeed
	do shell script "printf '%s' " & quoted form of body & " > " & quoted form of cmdFile & " && chmod +x " & quoted form of cmdFile & " && open " & quoted form of cmdFile
end runDoctor:

on openLog:sender
	do shell script "open -a Console " & quoted form of ((POSIX path of (path to home folder)) & "Library/Logs/PrinterRelay-" & firstQueue & ".log")
end openLog:

on hideIcon:sender
	current application's NSUserDefaults's standardUserDefaults()'s setBool:true forKey:"hidden"
	statusItem's setVisible:false
	display notification "To show it again, open the “USB Printer Relay” app or run: printer-relay --menubar show" with title "Menu bar icon hidden"
end hideIcon:

on reopen
	my startRelays()
	current application's NSUserDefaults's standardUserDefaults()'s setBool:false forKey:"hidden"
	statusItem's setVisible:true
end reopen

-- Start any installed relay service that is not loaded (e.g. after "Quit").
on startRelays()
	try
		do shell script "for p in \"$HOME\"/Library/LaunchAgents/com.printerrelay.*.plist; do [ -f \"$p\" ] || continue; l=$(basename \"$p\" .plist); launchctl print gui/$(id -u)/$l >/dev/null 2>&1 || launchctl bootstrap gui/$(id -u) \"$p\"; done"
	end try
end startRelays

-- "Quit" stops the relay services and the icon: the printer stops being shared until the app is opened again.
on quitAll:sender
	current application's NSApplication's sharedApplication()'s activateIgnoringOtherApps:true
	try
		if daemonSeen then
			display dialog "Quit the USB Printer Relay menu bar app?" & return & return & "Printers set up as 'always on' keep being shared, but you will not see this icon or get unplug alerts until you open USB Printer Relay again." with title "USB Printer Relay" buttons {"Cancel", "Quit"} default button "Quit" cancel button "Cancel" with icon note
		else
			display dialog "Quit USB Printer Relay?" & return & return & "Your USB printer will stop appearing on iPhones and iPads until you open USB Printer Relay again (or log in again)." with title "USB Printer Relay" buttons {"Cancel", "Quit"} default button "Quit" cancel button "Cancel" with icon note
		end if
	on error
		return
	end try
	try
		do shell script "for p in \"$HOME\"/Library/LaunchAgents/com.printerrelay.*.plist; do launchctl bootout gui/$(id -u)/$(basename \"$p\" .plist) 2>/dev/null; done"
	end try
	quit
end quitAll:

-- Small diagnostic log (kept short) so "no notification" can be investigated.
on logLine(txt)
	try
		do shell script "f=" & quoted form of (supportDir & "app.log") & "; echo \"$(date '+%F %T') \"" & quoted form of txt & " >> \"$f\"; tail -n 50 \"$f\" > \"$f.tmp\" && mv \"$f.tmp\" \"$f\""
	end try
end logLine

-- Lets people check that macOS shows our notifications (and fix it if not).
on testNotification:sender
	try
		display notification "If you can read this, alerts about your USB printer will show up like this." with title "USB Printer Relay"
		my logLine("test notification posted")
	on error errText
		my logLine("test notification error: " & errText)
	end try
end testNotification:

on openNotificationSettings:sender
	try
		do shell script "open 'x-apple.systempreferences:com.apple.Notifications-Settings.extension'"
	end try
end openNotificationSettings:

-- macOS does not ask for notification permission on its own for this kind of app, so on the
-- very first launch send a test notification and say where to switch alerts on if it did not show.
on firstRunGuide()
	set defs to current application's NSUserDefaults's standardUserDefaults()
	if (defs's boolForKey:"notifyGuided") as boolean then return
	defs's setBool:true forKey:"notifyGuided"
	try
		display notification "If you can read this, alerts about your USB printer will show up like this." with title "USB Printer Relay"
	end try
	current application's NSApplication's sharedApplication()'s activateIgnoringOtherApps:true
	try
		set answer to button returned of (display dialog "USB Printer Relay can alert you when your USB printer is unplugged or switched off." & return & return & "Did a notification just appear? If not, macOS may have notifications turned off for this app." with title "USB Printer Relay" buttons {"I saw it", "Open Notification Settings"} default button "I saw it" giving up after 90 with icon note)
		my logLine("first-run guide: " & answer)
		if answer is "Open Notification Settings" then
			do shell script "open 'x-apple.systempreferences:com.apple.Notifications-Settings.extension'"
		end if
	on error
		my logLine("first-run guide: dismissed")
	end try
end firstRunGuide

-- An always-on (LaunchDaemon) relay cannot show notifications itself, so watch its state here and
-- notify when it changes. The first time a printer is seen, only a problem (offline) is announced.
on watchAlwaysOn(queueName, stateText, modelText)
	set found to false
	repeat with i from 1 to count of seenStates
		set entry to item i of seenStates
		if entry starts with (queueName & "=") then
			set found to true
			set previous to text ((count of queueName) + 2) thru -1 of entry
			if previous is not stateText then
				set item i of seenStates to (queueName & "=" & stateText)
				my announce(stateText, modelText)
			end if
			exit repeat
		end if
	end repeat
	if not found then
		set end of seenStates to (queueName & "=" & stateText)
		if stateText is "offline" then my announce(stateText, modelText)
	end if
end watchAlwaysOn

on announce(stateText, modelText)
	try
		if stateText is "offline" then
			display notification (modelText & " is not detected on USB. Check the cable and that it is powered on. Jobs from iPhones will wait and print when it is back.") with title "USB printer not connected"
		else if stateText is "online" then
			display notification (modelText & " is ready to print.") with title "USB printer connected"
		end if
		my logLine("always-on notification: " & stateText)
	end try
end announce
