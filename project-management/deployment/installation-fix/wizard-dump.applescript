-- Phase A (IW-01-DEPLOY-FIX, étape 4) : ouvrir l'assistant « Nouveau projet »
-- de Xcode et décharger la structure de son interface, sans agir dessus.
-- Sert à découvrir les libellés exacts (FR/EN) avant le script d'exécution.
--
-- Usage (depuis Terminal) :
--   osascript "/Users/mohamed/git/xcode/iWorkout/project-management/deployment/installation-fix/wizard-dump.applescript"
--
-- Fin propre : l'assistant est fermé (Échap) ; aucun projet n'est créé.

on dump_element(el, depth, outRef)
	set indent to ""
	repeat depth times
		set indent to indent & "  "
	end repeat
	set role to "?"
	set title to ""
	set descr to ""
	set val to ""
	set kids to {}
	tell application "System Events"
		try
			set role to role of el
		end try
		try
			set t to title of el
			if t is not missing value then set title to t
		end try
		try
			set d to description of el
			if d is not missing value then set descr to d
		end try
		try
			set v to value of el
			if v is not missing value then set val to (v as string)
		end try
		if depth < 7 then
			try
				set kids to UI elements of el
			on error
				set kids to {}
			end try
		end if
	end tell
	set entry to indent & role
	if title is not "" then set entry to entry & " | title=" & title
	if descr is not "" then set entry to entry & " | desc=" & descr
	if val is not "" then
		if (length of val) > 80 then set val to text 1 thru 80 of val & "…"
		set entry to entry & " | val=" & val
	end if
	set outRef to outRef & entry & linefeed
	-- Descend dans les sous-éléments (profondeur limitée)
	repeat with k in kids
		set outRef to my dump_element(k, depth + 1, outRef)
	end repeat
	return outRef
end dump_element

tell application "Xcode" to activate
delay 2

tell application "System Events"
	tell process "Xcode"
		-- Ouvrir l'assistant (⌘N) puis attendre sa fenêtre (jusqu'à ~20 s)
		key code 49 using command down
		set wizName to ""
		repeat with i from 1 to 40
			set wNames to name of every window
			repeat with wn in wNames
				if wn contains "Nouveau projet" or wn contains "New Project" then
					set wizName to wn
				end if
			end repeat
			if wizName is not "" then exit repeat
			delay 0.5
		end repeat

		if wizName is "" then
			return "ECHEC : fenêtre de l'assistant introuvable après 20 s. Fenêtres : " & (wNames as string)
		end if

		set out to "FENETRE=" & wizName & linefeed
		set targetWin to first window whose name is wizName
		set out to my dump_element(targetWin, 0, out)

		-- Fermer proprement l'assistant
		key code 53
		delay 1
	end tell
end tell

return out
