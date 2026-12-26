;@Ahk2Exe-SetName Macro Keyboard Manager
;@Ahk2Exe-SetDescription 2nd Keyboard Macro Manager
;@Ahk2Exe-SetVersion 1.0.0.0
;@Ahk2Exe-SetProductName Macro Keyboard Manager

#NoEnv
SendMode Input
SetWorkingDir %A_ScriptDir%
#SingleInstance force
#Persistent
#include <AutoHotInterception>
#Include Neutron.ahk

global AHI := new AutoHotInterception()
global macroKeyboardId := 0
global isMacroEnabled := false
global isSelecting := false
global subscribedIds := []
global macros := {} ; Format: macros[scanCode] := {type: "Program", data: "...", keyName: "..."}
global selectedScanCode := ""
global neutron

; Register message listeners
OnMessage(0x0219, "WM_DEVICECHANGE")

; Configure system tray menu
Menu, Tray, NoStandard
Menu, Tray, Add, Show Manager, ShowManager
Menu, Tray, Add, Toggle Macro (Ctrl+F12), TrayToggleMacro
Menu, Tray, Add ; Separator
Menu, Tray, Add, Exit, ExitAppLabel
Menu, Tray, Default, Show Manager
Menu, Tray, Tip, Macro Keyboard Manager

; Create Neutron Window
neutron := new NeutronWindow()
neutron.Load("ui.html")
neutron.Gui("+LabelNeutron")
neutron.Show("w740 h620", "Macro Keyboard Manager")

; Load default config if it exists
defaultConfig := A_ScriptDir . "\default_config.ini"
if (FileExist(defaultConfig)) {
    LoadConfig(neutron, defaultConfig)
}
return

; Embed UI into EXE RCDATA for NeutronWindow.Load() without extracting to disk
FileInstall, ui.html, ui.html


NeutronClose:
    defaultConfig := A_ScriptDir . "\default_config.ini"
    SaveConfig(neutron, defaultConfig)
    neutron.Hide()
    TrayTip, Macro Keyboard Manager, Running in background. Double-click tray icon to open., 3
    return

NeutronSize:
    if (A_EventInfo == 1) { ; Minimized
        neutron.Hide()
        TrayTip, Macro Keyboard Manager, Running in background. Double-click tray icon to open., 3
    }
    return


; ---------------------------------------------------------
; Application Logic
; ---------------------------------------------------------

ToggleMacro(neutron, event := "") {
    global isMacroEnabled, isSelecting, macroKeyboardId, subscribedIds, AHI
    if (isSelecting) {
        ; Cancel selection
        isSelecting := false
        For index, subId in subscribedIds {
            AHI.UnsubscribeKeyboard(subId)
        }
        subscribedIds := []
        
        neutron.doc.getElementById("toggleBtn").innerText := "Enable Macro"
        neutron.doc.getElementById("toggleBtn").className := "btn btn-toggle"
        neutron.doc.getElementById("statusLabel").innerHTML := "Macro Status:<br><b>Disabled</b>"
        return
    }

    if (isMacroEnabled) {
        DisableMacro(neutron)
    } else {
        if (macroKeyboardId == 0) {
            SelectKeyboard(neutron)
        } else {
            EnableMacro(neutron)
        }
    }
}

EnableMacro(neutron) {
    global isSelecting, macroKeyboardId, isMacroEnabled, AHI
    if (isSelecting) {
        MsgBox, 48, Warning, Please finish selecting a keyboard first.
        return
    }
    if (macroKeyboardId == 0) {
        MsgBox, 48, Warning, Please select a keyboard first.
        return
    }
    ; Always unsubscribe first to avoid duplicate subscriptions
    AHI.UnsubscribeKeyboard(macroKeyboardId)
    isMacroEnabled := true
    
    ; Update UI
    neutron.doc.getElementById("toggleBtn").innerText := "Disable Macro"
    neutron.doc.getElementById("toggleBtn").className := "btn btn-toggle enabled"
    neutron.doc.getElementById("statusLabel").innerHTML := "Macro Status:<br><b>Enabled (ID: " . macroKeyboardId . ")</b>"
    
    AHI.SubscribeKeyboard(macroKeyboardId, true, Func("OnMacroKeyEvent"))
    TrayTip, Macro Enabled, Macro mode is ON., 2
}

DisableMacro(neutron) {
    global isMacroEnabled, macroKeyboardId, AHI
    isMacroEnabled := false
    AHI.UnsubscribeKeyboard(macroKeyboardId)
    
    ; Update UI
    neutron.doc.getElementById("toggleBtn").innerText := "Enable Macro"
    neutron.doc.getElementById("toggleBtn").className := "btn btn-toggle"
    neutron.doc.getElementById("statusLabel").innerHTML := "Macro Status:<br><b>Disabled</b>"
    
    TrayTip, Macro Disabled, Macro mode is OFF., 2
}

SelectKeyboard(neutron, event := "") {
    global isMacroEnabled, isSelecting, AHI, subscribedIds
    if (isMacroEnabled) {
        MsgBox, 48, Warning, Please disable macro mode first before selecting a new keyboard.
        return
    }
    isSelecting := true
    neutron.doc.getElementById("statusLabel").innerHTML := "Macro Status:<br><b>Selecting...</b>"
    
    ; Change button text to indicate selection cancel option
    neutron.doc.getElementById("toggleBtn").innerText := "Cancel Selection"
    neutron.doc.getElementById("toggleBtn").className := "btn btn-toggle enabled"
    
    ; Subscribe to all keyboards temporarily to catch which one is pressed
    DeviceList := AHI.GetDeviceList()
    Loop 10 {
        if (IsObject(DeviceList[A_Index])) {
            AHI.SubscribeKeyboard(A_Index, false, Func("OnSelectionEvent").Bind(A_Index))
            subscribedIds.Push(A_Index)
        }
    }
}

OnSelectionEvent(id, code, state) {
    global isSelecting, macroKeyboardId
    if (isSelecting && state == 1) {
        isSelecting := false
        macroKeyboardId := id
        ; Defer unsubscribe, DOM update, and MsgBox to main AHK thread outside CLR callback
        SetTimer, FinishKeyboardSelection, -10
    }
}

FinishKeyboardSelection:
    For index, subId in subscribedIds {
        AHI.UnsubscribeKeyboard(subId)
    }
    subscribedIds := []

    ; Automatically enable macro once keyboard is selected!
    EnableMacro(neutron)

    MsgBox, 64, Success, Keyboard ID %macroKeyboardId% selected and macro enabled!
return

ShowAsyncMsgBox(options, title, text) {
    fn := Func("DoShowMsgBox").Bind(options, title, text)
    SetTimer, % fn, -10
}

DoShowMsgBox(options, title, text) {
    MsgBox, % options, % title, % text
}

OnMacroKeyEvent(code, state) {
    global macros
    if (state == 1) { ; Key down
        if (macros.HasKey(code)) {
            action := macros[code]
            if (action.type == "Program") {
                target := FileExist(action.data) ? """" . action.data . """" : action.data
                Run, % target,, UseErrorLevel
                if (ErrorLevel)
                    ShowAsyncMsgBox(16, "Error", "Failed to run program:`n" . action.data)
            } else if (action.type == "Folder") {
                Run, % "explorer.exe """ . action.data . """",, UseErrorLevel
                if (ErrorLevel)
                    ShowAsyncMsgBox(16, "Error", "Failed to open folder:`n" . action.data)
            } else if (action.type == "Website") {
                targetUrl := action.data
                Run, chrome.exe "%targetUrl%",, UseErrorLevel
                if (ErrorLevel) {
                    if (!InStr(targetUrl, "://"))
                        targetUrl := "http://" . targetUrl
                    Run, %targetUrl%,, UseErrorLevel
                    if (ErrorLevel)
                        ShowAsyncMsgBox(16, "Error", "Failed to open website:`n" . action.data)
                }
            } else if (action.type == "Text") {
                ; Send text and support special keys (e.g. {Tab}, {Enter})
                SendTextWithKeys(action.data)
            }
        }
    }
}

WM_DEVICECHANGE(wParam, lParam) {
    ; 0x8000 = DBT_DEVICEARRIVAL
    ; 0x8004 = DBT_DEVICEREMOVECOMPLETE
    if (wParam == 0x8000 || wParam == 0x8004) {
        ; Use a timer to process outside the message handler thread
        SetTimer, HandleDeviceChange, -100
    }
}

HandleDeviceChange:
    if (isMacroEnabled) {
        isMacroEnabled := false
        if (macroKeyboardId != 0)
            AHI.UnsubscribeKeyboard(macroKeyboardId)
    }
    if (isSelecting) {
        isSelecting := false
        For index, subId in subscribedIds {
            AHI.UnsubscribeKeyboard(subId)
        }
        subscribedIds := []
    }
    macroKeyboardId := 0
    neutron.doc.getElementById("toggleBtn").innerText := "Enable Macro"
    neutron.doc.getElementById("toggleBtn").className := "btn btn-toggle"
    neutron.doc.getElementById("statusLabel").innerHTML := "Macro Status:<br><b>Disabled</b>"
    MsgBox, 48, Device Changed, Keyboard plugged/unplugged.`nMacro mode exited.`n`nPlease select your keyboard again.
return

; ---------------------------------------------------------
; GUI Event Handlers
; ---------------------------------------------------------

SetSelectedScanCode(neutron, sc) {
    global selectedScanCode
    selectedScanCode := (sc != "" && sc ~= "^\d+$") ? (sc + 0) : sc
}

SaveKeyMacro(neutron, event := "") {
    global macros, selectedScanCode
    
    InputKey := neutron.doc.getElementById("inputKey").value
    ActionType := neutron.doc.getElementById("actionType").value
    ActionData := neutron.doc.getElementById("actionData").value
    MacroName := neutron.doc.getElementById("inputName").value
    
    if (InputKey == "") {
        MsgBox, 48, Warning, Please press a key in the 'Press Key' field.
        return
    }
    if (ActionData == "") {
        MsgBox, 48, Warning, Please enter data (Path, URL, or Text) for the action.
        return
    }
    
    ; Convert InputKey to scan code
    scanCode := GetKeySC(InputKey)
    if (scanCode == 0 || scanCode == "") {
        MsgBox, 16, Error, Invalid key selected. Could not determine scan code for "%InputKey%".
        return
    }
    
    macros[scanCode] := {type: ActionType, data: ActionData, keyName: InputKey, name: MacroName}
    selectedScanCode := ""
    RefreshListView(neutron)
    
    ; Clear inputs for next entry
    neutron.doc.getElementById("inputKey").value := ""
    neutron.doc.getElementById("actionData").value := ""
    neutron.doc.getElementById("inputName").value := ""
}

DeleteKeyMacro(neutron, event := "") {
    global macros, selectedScanCode
    if (selectedScanCode == "") {
        MsgBox, 48, Warning, Please select a macro row first.
        return
    }
    macros.Delete(selectedScanCode)
    selectedScanCode := ""
    RefreshListView(neutron)
}

OnEditSelected(neutron, event := "") {
    global macros, selectedScanCode
    if (selectedScanCode == "") {
        MsgBox, 48, Warning, Please select a macro row first.
        return
    }
    if (macros.HasKey(selectedScanCode)) {
        neutron.doc.getElementById("inputKey").value := macros[selectedScanCode].keyName
        neutron.doc.getElementById("actionType").value := macros[selectedScanCode].type
        neutron.doc.getElementById("actionData").value := macros[selectedScanCode].data
        
        nameVal := macros[selectedScanCode].HasKey("name") ? macros[selectedScanCode].name : ""
        neutron.doc.getElementById("inputName").value := nameVal
    }
}

ClearForm(neutron, event := "") {
    neutron.doc.getElementById("inputKey").value := ""
    neutron.doc.getElementById("actionType").value := "Program"
    neutron.doc.getElementById("actionData").value := ""
    neutron.doc.getElementById("inputName").value := ""
}

GetMacroIconSvg(actionType) {
    if (actionType == "Program") {
        return "<svg class='macro-svg-icon' viewBox='0 0 512 512' xmlns='http://www.w3.org/2000/svg'>"
            . "<g fill='currentColor'>"
            . "<path d='M510.168,392.022l-45.594-57.326V93.611c0-11.662-9.458-21.12-21.12-21.12H68.546c-11.662,0-21.115,9.458-21.115,21.12v241.085L1.837,392.022C0.648,393.517,0,395.367,0,397.287v25.373c0,9.311,7.542,16.849,16.849,16.849h478.302c9.31,0,16.849-7.538,16.849-16.849v-25.373C512,395.367,511.36,393.517,510.168,392.022z M77.226,102.291h357.548v202.606H77.226V102.291z M304.121,419.47h-96.242v-25.478h96.242V419.47z'/>"
            . "<path d='M204.404,167.431c-0.117,0-0.225,0.036-0.31,0.096l-57.525,39.266c-0.152,0.112-0.242,0.277-0.242,0.467v10.556c0,0.189,0.09,0.363,0.242,0.458l57.525,39.266c0.086,0.069,0.194,0.104,0.31,0.104c0.087,0,0.177-0.026,0.255-0.069c0.181-0.096,0.298-0.286,0.298-0.493v-16.824c0-0.172-0.09-0.354-0.242-0.458l-39.94-27.267l39.94-27.258c0.152-0.112,0.242-0.277,0.242-0.467v-16.815c0-0.207-0.117-0.406-0.298-0.492C204.581,167.449,204.49,167.431,204.404,167.431z'/>"
            . "<path d='M306.07,167.527c-0.091-0.06-0.195-0.096-0.312-0.096c-0.09,0-0.177,0.018-0.259,0.07c-0.177,0.086-0.294,0.285-0.294,0.492v16.824c0,0.182,0.091,0.355,0.242,0.458l39.94,27.258l-39.94,27.267c-0.151,0.104-0.242,0.285-0.242,0.466v16.815c0,0.207,0.117,0.397,0.294,0.493c0.082,0.043,0.169,0.069,0.259,0.069c0.117,0,0.22-0.034,0.312-0.104l57.52-39.266c0.164-0.095,0.25-0.268,0.25-0.458v-10.556c0-0.19-0.086-0.355-0.25-0.467L306.07,167.527z'/>"
            . "<path d='M281.375,158.224h-16.08c-0.237,0-0.449,0.147-0.522,0.372L228.26,264.473c-0.056,0.164-0.026,0.354,0.074,0.492c0.109,0.147,0.277,0.242,0.454,0.242h16.08c0.238,0,0.45-0.156,0.523-0.38l36.508-105.859c0.061-0.172,0.03-0.363-0.069-0.51C281.721,158.311,281.553,158.224,281.375,158.224z'/>"
            . "</g></svg>"
    } else if (actionType == "Folder") {
        return "<svg class='macro-svg-icon' viewBox='0 0 24 24' fill='none' xmlns='http://www.w3.org/2000/svg'>"
            . "<path d='M14 14H10' stroke='currentColor' stroke-width='1.5' stroke-linecap='round'/>"
            . "<path d='M2 6.94975C2 6.06722 2 5.62595 2.06935 5.25839C2.37464 3.64031 3.64031 2.37464 5.25839 2.06935C5.62595 2 6.06722 2 6.94975 2C7.33642 2 7.52976 2 7.71557 2.01738C8.51665 2.09229 9.27652 2.40704 9.89594 2.92051C10.0396 3.03961 10.1763 3.17633 10.4497 3.44975L11 4C11.8158 4.81578 12.2237 5.22367 12.7121 5.49543C12.9804 5.64471 13.2651 5.7626 13.5604 5.84678C14.0979 6 14.6747 6 15.8284 6H16.2021C18.8345 6 20.1506 6 21.0062 6.76946C21.0849 6.84024 21.1598 6.91514 21.2305 6.99383C22 7.84935 22 9.16554 22 11.7979V14C22 17.7712 22 19.6569 20.8284 20.8284C19.6569 22 17.7712 22 14 22H10C6.22876 22 4.34315 22 3.17157 20.8284C2 19.6569 2 17.7712 2 14V6.94975Z' stroke='currentColor' stroke-width='1.5'/>"
            . "</svg>"
    } else if (actionType == "Website") {
        return "<svg class='macro-svg-icon' viewBox='0 0 100 100' xmlns='http://www.w3.org/2000/svg'>"
            . "<circle cx='50' cy='50' r='32' fill='none' stroke='currentColor' stroke-width='5'/>"
            . "<ellipse cx='50' cy='50' rx='15' ry='32' fill='none' stroke='currentColor' stroke-width='3.5'/>"
            . "<line x1='21.7' y1='35' x2='78.3' y2='35' stroke='currentColor' stroke-width='3.5'/>"
            . "<line x1='18' y1='50' x2='82' y2='50' stroke='currentColor' stroke-width='3.5'/>"
            . "<line x1='21.7' y1='65' x2='78.3' y2='65' stroke='currentColor' stroke-width='3.5'/>"
            . "<line x1='50' y1='18' x2='50' y2='82' stroke='currentColor' stroke-width='3.5'/>"
            . "<ellipse cx='50' cy='54' rx='45' ry='16' fill='none' stroke='currentColor' stroke-width='5' stroke-dasharray='70 71' stroke-dashoffset='0' transform='rotate(-22 50 54)'/>"
            . "<ellipse cx='50' cy='54' rx='45' ry='16' fill='none' stroke='currentColor' stroke-width='5' stroke-dasharray='71 70' stroke-dashoffset='-70' transform='rotate(-22 50 54)'/>"
            . "<polygon points='10,42 5,36 18,40' fill='currentColor' transform='rotate(-22 50 54)'/>"
            . "<polygon points='90,66 95,72 82,68' fill='currentColor' transform='rotate(-22 50 54)'/>"
            . "</svg>"
    } else if (actionType == "Text") {
        return "<svg class='macro-svg-icon' viewBox='0 0 24 24' fill='none' xmlns='http://www.w3.org/2000/svg'>"
            . "<path d='M13 7L3 7' stroke='currentColor' stroke-width='1.5' stroke-linecap='round'/>"
            . "<path d='M10 12H3' stroke='currentColor' stroke-width='1.5' stroke-linecap='round'/>"
            . "<path d='M8 17H3' stroke='currentColor' stroke-width='1.5' stroke-linecap='round'/>"
            . "<path d='M11.3161 16.6922C11.1461 17.07 11.3145 17.514 11.6922 17.6839C12.07 17.8539 12.514 17.6855 12.6839 17.3078L11.3161 16.6922ZM16.5 7L17.1839 6.69223C17.0628 6.42309 16.7951 6.25 16.5 6.25C16.2049 6.25 15.9372 6.42309 15.8161 6.69223L16.5 7ZM20.3161 17.3078C20.486 17.6855 20.93 17.8539 21.3078 17.6839C21.6855 17.514 21.8539 17.07 21.6839 16.6922L20.3161 17.3078ZM19.3636 13.3636L20.0476 13.0559L19.3636 13.3636ZM13.6364 12.6136C13.2222 12.6136 12.8864 12.9494 12.8864 13.3636C12.8864 13.7779 13.2222 14.1136 13.6364 14.1136V12.6136ZM12.6839 17.3078L17.1839 7.30777L15.8161 6.69223L11.3161 16.6922L12.6839 17.3078ZM21.6839 16.6922L20.0476 13.0559L18.6797 13.6714L20.3161 17.3078L21.6839 16.6922ZM20.0476 13.0559L17.1839 6.69223L15.8161 7.30777L18.6797 13.6714L20.0476 13.0559ZM19.3636 12.6136H13.6364V14.1136H19.3636V12.6136Z' fill='currentColor'/>"
            . "</svg>"
    }
    return "<svg class='macro-svg-icon' viewBox='0 0 24 24' fill='none' xmlns='http://www.w3.org/2000/svg'>"
        . "<rect x='2' y='5' width='20' height='14' rx='2' stroke='currentColor' stroke-width='1.5'/>"
        . "<path d='M6 9H6.01M10 9H10.01M14 9H14.01M18 9H18.01M6 12H6.01M10 12H10.01M14 12H14.01M18 12H18.01M8 15H16' stroke='currentColor' stroke-width='1.5' stroke-linecap='round'/>"
        . "</svg>"
}

RefreshListView(neutron) {
    global macros
    html := ""
    For sc, action in macros {
        iconSvg := GetMacroIconSvg(action.type)
            
        macroName := action.HasKey("name") ? action.name : ""
        if (macroName == "") {
            titleText := action.keyName . " Macro"
            detailsText := action.data
        } else {
            titleText := macroName
            detailsText := action.keyName . " -> " . action.data
        }
        
        ; Escape strings for HTML
        StringReplace, titleText, titleText, &, &amp;, All
        StringReplace, titleText, titleText, <, &lt;, All
        StringReplace, titleText, titleText, >, &gt;, All
        StringReplace, titleText, titleText, ", &quot;, All
        
        StringReplace, detailsText, detailsText, &, &amp;, All
        StringReplace, detailsText, detailsText, <, &lt;, All
        StringReplace, detailsText, detailsText, >, &gt;, All
        StringReplace, detailsText, detailsText, ", &quot;, All
        
        html .= "<div class='macro-item' id='macro_" . sc . "' onclick='selectMacro(""" . sc . """)'>"
        html .= "  <span class='macro-icon'>" . iconSvg . "</span>"
        html .= "  <div class='macro-content'>"
        html .= "    <div class='macro-title'>" . titleText . "</div>"
        html .= "    <div class='macro-details'>" . detailsText . "</div>"
        html .= "  </div>"
        html .= "</div>"
    }
    neutron.doc.getElementById("macroList").innerHTML := html
}

SaveConfig(neutron, filePath) {
    global macros
    
    ; Delete existing file to avoid remnants
    if (FileExist(filePath)) {
        FileDelete, %filePath%
        if (ErrorLevel)
            return false
    }
    
    ; Save Macros
    For sc, action in macros {
        IniWrite, % action.keyName, %filePath%, Macro_%sc%, KeyName
        if (ErrorLevel)
            return false
        IniWrite, % action.type, %filePath%, Macro_%sc%, Type
        if (ErrorLevel)
            return false
        IniWrite, % action.data, %filePath%, Macro_%sc%, Data
        if (ErrorLevel)
            return false
        
        macroName := action.HasKey("name") ? action.name : ""
        IniWrite, % macroName, %filePath%, Macro_%sc%, Name
        if (ErrorLevel)
            return false
    }
    return true
}

LoadConfig(neutron, filePath) {
    global macros, selectedScanCode
    if (!FileExist(filePath))
        return false
        
    ; Read all sections
    IniRead, SectionNames, %filePath%
    if (SectionNames == "")
        return false
        
    macros := {}
    selectedScanCode := ""
    Loop, Parse, SectionNames, `n
    {
        section := A_LoopField
        if (InStr(section, "Macro_") == 1) {
            scRaw := SubStr(section, 7)
            sc := (scRaw ~= "^\d+$") ? (scRaw + 0) : scRaw
            IniRead, keyName, %filePath%, %section%, KeyName, % ""
            IniRead, type, %filePath%, %section%, Type, % ""
            IniRead, data, %filePath%, %section%, Data, % ""
            IniRead, name, %filePath%, %section%, Name, % ""
            if (keyName != "" && type != "")
                macros[sc] := {type: type, data: data, keyName: keyName, name: name}
        }
    }
    RefreshListView(neutron)
    return true
}

SaveConfigToFile(neutron, event := "") {
    FileSelectFile, SelectedFile, S16, %A_ScriptDir%\macro_config.ini, Save Config As, INI Documents (*.ini)
    if (SelectedFile = "")
        return
    if !InStr(SelectedFile, ".ini")
        SelectedFile .= ".ini"
        
    if (SaveConfig(neutron, SelectedFile)) {
        MsgBox, 64, Success, Configuration saved successfully to:`n%SelectedFile%
    } else {
        MsgBox, 16, Error, Failed to save configuration to:`n%SelectedFile%
    }
}

LoadConfigFromFile(neutron, event := "") {
    FileSelectFile, SelectedFile, 3, %A_ScriptDir%, Load Config, INI Documents (*.ini)
    if (SelectedFile = "")
        return
    
    if (LoadConfig(neutron, SelectedFile)) {
        MsgBox, 64, Success, Configuration loaded successfully.
    } else {
        MsgBox, 16, Error, Invalid or empty config file.
    }
}

; ---------------------------------------------------------
; Hotkeys
; ---------------------------------------------------------

; Ctrl + F12 to toggle macro keyboard enabling and selection
^F12::
    ToggleMacro(neutron)
    return

SendTextWithKeys(data) {
    pos := 1
    while (pos <= StrLen(data)) {
        nextBrace := InStr(data, "{", , pos)
        if (nextBrace == 0) {
            remaining := SubStr(data, pos)
            SendInput, % "{Raw}" . remaining
            break
        }
        
        if (nextBrace > pos) {
            before := SubStr(data, pos, nextBrace - pos)
            SendInput, % "{Raw}" . before
        }
        
        closeBrace := InStr(data, "}", , nextBrace)
        if (closeBrace == 0) {
            remaining := SubStr(data, nextBrace)
            SendInput, % "{Raw}" . remaining
            break
        }
        
        tag := SubStr(data, nextBrace, closeBrace - nextBrace + 1)
        tagName := SubStr(tag, 2, StrLen(tag) - 2)
        
        StringLower, lowerTagName, tagName
        
        isKey := false
        if (lowerTagName = "tab" || lowerTagName = "enter" || lowerTagName = "space" 
            || lowerTagName = "esc" || lowerTagName = "escape" || lowerTagName = "backspace" || lowerTagName = "bs"
            || lowerTagName = "delete" || lowerTagName = "del" || lowerTagName = "insert" || lowerTagName = "ins"
            || lowerTagName = "up" || lowerTagName = "down" || lowerTagName = "left" || lowerTagName = "right"
            || lowerTagName = "home" || lowerTagName = "end" || lowerTagName = "pgup" || lowerTagName = "pgdn"
            || RegExMatch(lowerTagName, "^f\d{1,2}$")) {
            isKey := true
        }
        
        if (isKey) {
            SendInput, % tag
        } else {
            SendInput, % "{Raw}" . tag
        }
        
        pos := closeBrace + 1
    }
}

; ---------------------------------------------------------
; System Tray Menu Handlers
; ---------------------------------------------------------

ShowManager:
    neutron.Show()
    return

TrayToggleMacro:
    ToggleMacro(neutron)
    return

ExitAppLabel:
    if (isMacroEnabled && macroKeyboardId != 0)
        AHI.UnsubscribeKeyboard(macroKeyboardId)
    if (isSelecting) {
        For index, subId in subscribedIds {
            AHI.UnsubscribeKeyboard(subId)
        }
    }
    defaultConfig := A_ScriptDir . "\default_config.ini"
    SaveConfig(neutron, defaultConfig)
    ExitApp
