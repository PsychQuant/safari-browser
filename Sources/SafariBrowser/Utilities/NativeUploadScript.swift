import Foundation

/// One bounded native chooser transaction. The clipboard lease belongs to the
/// Swift caller; this script only verifies that its file URL is still owned.
/// AX acknowledgments never count as upload completion.
enum NativeUploadScript {
    /// The number the script ends with when its time is over. It stops itself before the watchdog of the process does,
    /// to leave time to clean up; for the caller both are the same timeout.
    static let deadlineOver = 9004
    /// Added to an error that comes after the file field was clicked. A timeout has words of its own.
    /// Added when a file can have reached the page and the page did not say what it got.
    static let pageMayHaveTheFile = ". The page may have the file already: look at it before another try"
    static let dialogMayBeOpen = ". The file dialog of Safari may still be open: press Esc in it before another try"

    private static func stateKey(_ nonce: String) -> String { "__sbNativeUpload_" + nonce }

    /// The receipt literal occurs only in this initializer's private scope. No
    /// later query embeds it and exposed function source cannot reveal it.
    static func initializeJS(selector: String, nonce: String, fileName: String, fileSize: Int64,
                             modificationTimeMilliseconds: Int64, receiptToken: String, lifetimeMilliseconds: Double = 30_000) -> String {
        """
        (function(){
            'use strict';
            var key='\(stateKey(nonce).escapedForJS)';
            var call=Function.prototype.call.bind(Function.prototype.call);
            var own=Object.prototype.hasOwnProperty, descriptor=Object.getOwnPropertyDescriptor;
            var define=Object.defineProperty, freeze=Object.freeze;
            if(call(own,window,key)) return 'STATE_COLLISION';
            var el=\(selector.resolveRefJS);
            if(!el) return 'NOT_FOUND';
            if(el.tagName!=='INPUT' || el.type!=='file' || el.webkitdirectory || el.hasAttribute('webkitdirectory') || el.disabled || !el.isConnected || el.ownerDocument!==document) return 'INVALID_INPUT';
            var receipt='\(receiptToken.escapedForJS)', expectedName='\(fileName.escapedForJS)';
            var expectedSize=\(fileSize), expectedModified=\(modificationTimeMilliseconds);
            var doc=document, pageURL=window.location.href, status=null, stopped=false, disposed=false, timer=null, api;
            var schedule=window.setTimeout, cancel=window.clearTimeout;
            var add=EventTarget.prototype.addEventListener, remove=EventTarget.prototype.removeEventListener;
            var target=descriptor(Event.prototype,'target').get;
            var files=descriptor(HTMLInputElement.prototype,'files').get;
            var length=descriptor(FileList.prototype,'length').get, item=FileList.prototype.item;
            var name=descriptor(File.prototype,'name').get, modified=descriptor(File.prototype,'lastModified').get;
            var size=descriptor(Blob.prototype,'size').get;
            var normalize=String.prototype.normalize, finite=Number.isFinite, abs=Math.abs, trunc=Math.trunc;
            function owner(){
                if(disposed || doc!==document || pageURL!==window.location.href || !el ||
                   !el.isConnected || el.disabled || el.ownerDocument!==document || el.type!=='file' ||
                   el.webkitdirectory || el.hasAttribute('webkitdirectory') || el!==\(selector.resolveRefJS)) return 'OWNER_CHANGED';
                return 'OK';
            }
            // These are the native FileList values visible when this listener
            // runs. Earlier page listeners can replace that list; a trusted DOM
            // event does not carry an immutable file snapshot.
            function validate(){
                var list=call(files,el);
                if(!list || call(length,list)!==1) return 'MISMATCH_COUNT';
                var f=call(item,list,0), n=call(name,f), s=call(size,f), m=call(modified,f);
                if(typeof n!=='string' || call(normalize,n,'NFC')!==call(normalize,expectedName,'NFC')) return 'MISMATCH_NAME';
                if(s!==expectedSize) return 'MISMATCH_SIZE';
                // WebKit can expose seconds truncated toward zero; accept only
                // that representation or the original millisecond value.
                if(!finite(m) || (abs(m-expectedModified)>1 && m!==trunc(expectedModified/1000)*1000)) return 'MISMATCH_TIME';
                return 'MATCH';
            }
            function listener(event){
                if(disposed || status!==null) return;
                try {
                    if(call(target,event)!==el || event.isTrusted!==true) return;
                    if(owner()!=='OK'){status='OWNER_CHANGED';return;}
                    status=validate();
                } catch (_) {status='OWNER_CHANGED';}
            }
            // The dialog closed without a new file: it was cancelled, or the field holds that file already.
            function cancelled(event){
                if(disposed) return;
                try {if(call(target,event)===el && event.isTrusted===true) stopped=true;} catch (_) {}
            }
            function read(){
                if(disposed) return 'OWNER_CHANGED';
                if(status==='MATCH') return receipt;
                if(status!==null) return status;
                if(stopped) return 'CANCELLED';
                return owner()==='OK' ? 'PENDING' : 'OWNER_CHANGED';
            }
            function open(){
                var result=owner();
                if(result!=='OK') return result;
                el.click();
                return 'OK';
            }
            function dispose(){
                if(disposed) return 'SKIPPED';
                disposed=true;
                if(timer!==null){call(cancel,window,timer);timer=null;}
                call(remove,window,'cancel',cancelled,true);
                call(remove,window,'input',listener,true);
                call(remove,window,'change',listener,true);
                el=null; doc=null; receipt=null; status=null; expectedName=null;
                if(window[key]===api) delete window[key];
                return 'OK';
            }
            api=freeze({read:read,owner:owner,open:open,dispose:dispose});
            define(window,key,{value:api,configurable:true});
            call(add,window,'cancel',cancelled,true);
            call(add,window,'input',listener,true);
            call(add,window,'change',listener,true);
            // Best effort only: background pages may throttle timers.
            timer=call(schedule,window,dispose,\(lifetimeMilliseconds));
            return 'OK';
        })()
        """
    }

    static func ownerJS(selector: String, nonce: String) -> String {
        "(function(){var state=window['\(stateKey(nonce).escapedForJS)'];return state && typeof state.owner==='function' ? state.owner() : 'OWNER_CHANGED';})()"
    }

    static func openJS(selector: String, nonce: String) -> String {
        "(function(){var state=window['\(stateKey(nonce).escapedForJS)'];return state && typeof state.open==='function' ? state.open() : 'OWNER_CHANGED';})()"
    }

    /// Raw receipt or diagnostic only. The native caller must compare the receipt
    /// outside the page realm; an untrusted replacement returning OK is not proof.
    static func completionJS(selector: String, nonce: String) -> String {
        "(function(){var state=window['\(stateKey(nonce).escapedForJS)'];return state && typeof state.read==='function' ? state.read() : 'OWNER_CHANGED';})()"
    }

    static func cleanupJS(nonce: String) -> String {
        "(function(){var state=window['\(stateKey(nonce).escapedForJS)'];return state && typeof state.dispose==='function' ? state.dispose() : 'SKIPPED';})()"
    }

    /// Kept as a fragment so tests can execute the actual guard with private,
    /// deterministic clock/pasteboard/owner adapters and no Safari interaction.
    static func stateGuardScript() -> String {
        """
        my checkUploadDeadline()
        my checkUploadClipboard()
        my verifyUploadOwner()
        my checkUploadDeadline()
        my checkUploadClipboard()
        """
    }

    /// The token never occurs in a subsequent page query. A replaced page
    /// state can return status text, but only this exact private receipt succeeds.
    static func receiptValidationScript(receiptToken: String) -> String {
        """
        considering case
            if rawReceipt is "\(receiptToken.escapedForAppleScript)" then return "OK"
            if rawReceipt is in {"PENDING", "CANCELLED", "OWNER_CHANGED", "MISMATCH_COUNT", "MISMATCH_NAME", "MISMATCH_SIZE", "MISMATCH_TIME"} then return rawReceipt
        end considering
        return "INVALID_RECEIPT"
        """
    }

    static func requestedTargetGuardScript() -> String {
        """
        my checkUploadDeadline()
        my checkUploadClipboard()
        set requestedTargetMatches to (current application's SBNativeUploadBridge's targetMatchesWindow:uploadWindowID urlString:uploadPageURL) as boolean
        my checkUploadDeadline()
        my checkUploadClipboard()
        if not requestedTargetMatches then error "SB_TARGET_CHANGED" number \(SafariBridge.WindowLevelMarker.targetChanged)
        """
    }

    static func make(selector: String, path: String, fileSize: Int64, modificationTimeMilliseconds: Int64, clipboardChangeCount: Int, timeout: Double, nonce: String, windowID: Int, tabIndex: Int? = nil, deadlineUptime: Double? = nil, targetCheckRequired: Bool = false) -> String {
        let requestedTargetHandler = targetCheckRequired ? """
        on verifyUploadRequestedTarget()
            \(requestedTargetGuardScript())
        end verifyUploadRequestedTarget
        """ : ""
        let requestedTargetCheck = targetCheckRequired ? "my verifyUploadRequestedTarget()" : ""
        let receiptToken = "SB_UPLOAD_RECEIPT:" + UUID().uuidString
        let initial = initializeJS(selector: selector, nonce: nonce,
            fileName: URL(fileURLWithPath: path).lastPathComponent, fileSize: fileSize,
            modificationTimeMilliseconds: modificationTimeMilliseconds,
            receiptToken: receiptToken, lifetimeMilliseconds: (timeout + 3) * 1000).escapedForAppleScript
        let owner = ownerJS(selector: selector, nonce: nonce).escapedForAppleScript
        let open = openJS(selector: selector, nonce: nonce).escapedForAppleScript
        let completion = completionJS(selector: selector, nonce: nonce).escapedForAppleScript
        let cleanup = cleanupJS(nonce: nonce).escapedForAppleScript
        // The markers of the window-level commands (#353): nothing was opened yet when one of them ends the script.
        let tabIsThere = tabIndex.map { SafariBridge.tabGoneCheck(windowReference: "window id \(windowID)", tab: $0) } ?? ""
        let expectedTabGuard = tabIndex.map { "if uploadTabIndex is not \($0) then error \"SB_TARGET_CHANGED\" number \(SafariBridge.WindowLevelMarker.targetChanged)" } ?? ""
        // Production provides an absolute monotonic deadline before spawning
        // osascript, reserving time within its unchanged watchdog for cleanup.
        let endTime = deadlineUptime.map(String.init(describing:))
            ?? "((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) + \(timeout)"
        return """
        use framework "Foundation"
        use framework "AppKit"
        use scripting additions

        property uploadWindowID : missing value
        property uploadPageURL : missing value
        property uploadTabIndex : missing value
        property uploadEndTime : 0
        property uploadEditItem : missing value
        property uploadMenuTracking : false
        property uploadMenuCancelAttempted : false
        property uploadInitialized : false
        property uploadOpened : false
        property uploadPasted : false
        property uploadResultKnown : false
        property uploadFrontLimit : 10
        property uploadUnclearLimit : 3
        property uploadFreshLimit : \(NativeUploadWorkerContext.freshLimit)
        property uploadLookLimit : 0.75

        on checkUploadDeadline()
            if ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) >= uploadEndTime then error "Native upload deadline expired" number \(deadlineOver)
        end checkUploadDeadline

        on checkUploadClipboard()
            if ((current application's NSPasteboard's generalPasteboard()'s changeCount()) as integer) is not \(clipboardChangeCount) then error "Clipboard changed during native upload; no further file action was sent"
        end checkUploadClipboard

        -- Safari's window and its file dialog, by the accessibility API and not by System Events, which is some
        -- hundred times slower (#169). Safari can be busy for a moment, or its dialog be changing, so it is asked five
        -- times. What still cannot be read is no answer, and then nothing more is done.
        on lookAt(uploadQuestion)
            repeat with uploadLook from 1 to 5
                set uploadAnswer to (current application's SBNativeUploadBridge's lookAt:uploadQuestion) as text
                if uploadAnswer is not "UNKNOWN" then return uploadAnswer
                my checkUploadDeadline()
                if uploadLook < 5 then delay 0.1
            end repeat
            error "Safari's window could not be read; no further file action was sent"
        end lookAt

        -- macOS can refuse to bring Safari to the front, for example while it asks for a password.
        on waitForUploadFront()
            set uploadFrontEnd to ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) + uploadFrontLimit
            repeat
                my checkUploadDeadline()
                my checkUploadClipboard()
                if my lookAt("front") is "YES" then return
                if ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) >= uploadFrontEnd then error "Safari did not come to the front, so nothing was clicked. Look for a window of macOS that asks for something, such as a password, and answer or close it before another try"
                delay 0.05
            end repeat
        end waitForUploadFront
        on verifyUploadFrontmost()
            if my lookAt("front") is not "YES" then error "Safari lost focus during native upload"
        end verifyUploadFrontmost

        on uploadSheetCount()
            return (my lookAt("sheets")) as integer
        end uploadSheetCount

        \(requestedTargetHandler)

        on acceptedReceipt(rawReceipt)
            \(receiptValidationScript(receiptToken: receiptToken))
        end acceptedReceipt

        -- The tab by its place, and not the one in front: a page can open another tab when it gets the file.
        -- Only the page that this script prepared has the receipt.
        on readUploadCompletion()
            tell application "Safari" to set rawReceipt to do JavaScript "\(completion)" in tab uploadTabIndex of window id uploadWindowID
            return my acceptedReceipt(rawReceipt)
        end readUploadCompletion

        on refuseUploadResult(uploadResult)
            if uploadResult is "CANCELLED" or uploadResult starts with "MISMATCH" then set uploadResultKnown to true
            if uploadResult is "CANCELLED" then error "The file dialog closed and the page got no new file: it was cancelled, or the field holds this file already"
            if uploadResult is "OWNER_CHANGED" then error "The page or its file field changed while the file dialog was open"
            if uploadResult starts with "MISMATCH" then error "Native upload selected file verification failed: the page got another file (" & uploadResult & ")"
            error "Native upload selected file verification failed: the page gave no valid answer"
        end refuseUploadResult

        -- "open", "none", or "unknown" when that cannot be seen: it only decides what an error says.
        on uploadSheetState()
            try
                with timeout of 1 second
                    tell application "Safari" to set frontID to id of front window
                    if frontID is not uploadWindowID then return "unknown"
                    -- With a time of its own: this is also asked when that of the upload is over.
                    set sheetAnswer to (current application's SBNativeUploadBridge's lookAfterwardsAt:"sheets") as text
                end timeout
                if sheetAnswer is "0" then return "none"
                if sheetAnswer is not "UNKNOWN" then return "open"
            end try
            return "unknown"
        end uploadSheetState

        -- Before an error after the click is reported: the page can have the file by now, and then the upload worked.
        -- A dialog that is still seen can be closing, so it does not end this. Safari may not answer: each question is short.
        on lastLookAtUpload()
            set lastLook to "UNKNOWN"
            set lookEnd to ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) + 1
            repeat 10 times
                set lastLook to "UNKNOWN"
                try
                    with timeout of 1 second
                        tell application "Safari" to set rawReceipt to do JavaScript "\(completion)" in tab uploadTabIndex of window id uploadWindowID
                    end timeout
                    set lastLook to my acceptedReceipt(rawReceipt)
                end try
                if lastLook is not "PENDING" then return lastLook
                if ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) >= lookEnd then return lastLook
                delay 0.1
            end repeat
            return lastLook
        end lastLookAtUpload

        -- The page has the file, so its dialog is closing. The next command should not meet it; nothing else depends on
        -- it. At the end of the time it stops: what is left then is for the clean-up, before the worker is ended.
        on waitForUploadSheetToClose()
            repeat 30 times
                if my uploadSheetState() is not "open" then return
                try
                    my checkUploadDeadline()
                on error
                    return
                end try
                delay 0.1
            end repeat
        end waitForUploadSheetToClose

        on readUploadSelection()
            return (current application's SBNativeUploadBridge's selectionForWindow:uploadWindowID) as text
        end readUploadSelection

        on verifyUploadNativeTarget()
            tell application "Safari"
                if not (exists window id uploadWindowID) then error "Native upload target window disappeared"
                if index of current tab of window id uploadWindowID is not uploadTabIndex then error "Native upload target tab changed"
                considering case
                    if URL of current tab of window id uploadWindowID is not uploadPageURL then error "Native upload target page changed"
                end considering
            end tell
        end verifyUploadNativeTarget

        on verifyUploadOwner()
            my verifyUploadNativeTarget()
            tell application "Safari"
                if id of front window is not uploadWindowID then error "Native upload target window changed"
                if (do JavaScript "\(owner)" in current tab of window id uploadWindowID) is not "OK" then error "Native upload target tab, document or input changed"
            end tell
            my verifyUploadFrontmost()
        end verifyUploadOwner

        on verifyUploadState()
            \(stateGuardScript())
        end verifyUploadState

        -- Page handlers can have consumed the input or changed its same-document
        -- URL. This checks what the next file action needs apart from them.
        on verifyUploadCompletionTarget()
            my checkUploadDeadline()
            my checkUploadClipboard()
            tell application "Safari"
                if not (exists window id uploadWindowID) then error "Native upload target window disappeared"
                if index of current tab of window id uploadWindowID is not uploadTabIndex then error "Native upload target tab changed"
                if id of front window is not uploadWindowID then error "Native upload target window changed"
            end tell
            my verifyUploadFrontmost()
            my checkUploadDeadline()
            my checkUploadClipboard()
        end verifyUploadCompletionTarget

        -- While the Edit menu is open Safari does not answer Apple events, so its window is known by the id that the
        -- accessibility API has for it.
        on verifyUploadAXOwner()
            my verifyUploadFrontmost()
            if my lookAt("first") is not "YES" then error "The window in front changed while the Edit menu was open"
        end verifyUploadAXOwner

        on verifyUploadAXPanel()
            if my uploadSheetCount() is not 1 then error "The unique owned file dialog is unavailable"
            if my lookAt("nested") is not "NO" then error "Nested sheet appeared; no file confirmation was sent"
        end verifyUploadAXPanel

        on verifyUploadPanel()
            my verifyUploadState()
            my verifyUploadAXPanel()
        end verifyUploadPanel

        -- Right before Paste: the first of these answers is not older than two seconds then.
        on verifyFreshUploadMenuState()
            repeat 5 times
                set uploadCheckStart to ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)
                my verifyUploadMenuState()
                if (((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) - uploadCheckStart) <= uploadFreshLimit then return
            end repeat
            error "Safari answered too slowly to be sure of its window; nothing was pasted"
        end verifyFreshUploadMenuState

        -- Safari AppleEvents can block while its Edit menu tracks. Within that
        -- interval, use only the window in front, its sheet, clock and clipboard.
        on verifyUploadMenuState()
            my checkUploadDeadline()
            my checkUploadClipboard()
            my verifyUploadAXOwner()
            my verifyUploadAXPanel()
            my checkUploadDeadline()
            my checkUploadClipboard()
        end verifyUploadMenuState

        -- Menu attributes remain unchanged after Paste on measured
        -- Safari builds. Explicit AXCancel ends this script's Edit tracking;
        -- it is never a file confirmation and is dispatched at most once.
        on closeOwnedUploadMenu()
            if not uploadMenuTracking then return
            if uploadMenuCancelAttempted then error "Edit menu close outcome is uncertain; no further upload action was sent"
            set uploadMenuCancelAttempted to true
            tell application "System Events" to tell process "Safari"
                perform action "AXCancel" of menu 1 of uploadEditItem
            end tell
            set uploadMenuTracking to false
        end closeOwnedUploadMenu

        on cancelOwnedUploadMenu()
            if not uploadMenuTracking then return
            if uploadMenuCancelAttempted then return
            try
                with timeout of 1 second
                    my closeOwnedUploadMenu()
                end timeout
            end try
        end cancelOwnedUploadMenu

        on cleanupUploadPage()
            if uploadMenuTracking then return
            if not uploadInitialized then return
            -- Best effort only: each cleanup AppleEvent has a short timeout;
            -- the outer watchdog still bounds stalled IPC or process death.
            try
                with timeout of 1 second
                    tell application "Safari"
                        do JavaScript "\(cleanup)" in tab uploadTabIndex of window id uploadWindowID
                    end tell
                end timeout
            end try
        end cleanupUploadPage

        set uploadEndTime to \(endTime)
        my checkUploadDeadline()
        my checkUploadClipboard()
        tell application "Safari"
            set uploadWindowID to \(windowID)
            \(SafariBridge.windowGoneCheck(windowID: windowID))
            \(tabIsThere)
            set uploadTabIndex to index of current tab of window id uploadWindowID
            \(expectedTabGuard)
            set uploadPageURL to URL of current tab of window id uploadWindowID
            \(requestedTargetCheck)
            my checkUploadDeadline()
            my checkUploadClipboard()
            my verifyUploadNativeTarget()
            set index of window id uploadWindowID to 1
            my checkUploadDeadline()
            my checkUploadClipboard()
            my verifyUploadNativeTarget()
            activate
        end tell
        try
            my waitForUploadFront()
            my verifyUploadNativeTarget()
            tell application "Safari"
                if id of front window is not uploadWindowID then error "Native upload target window changed before opening"
                considering case
                    if URL of current tab of window id uploadWindowID is not uploadPageURL then error "Native upload target page changed before opening"
                end considering
            end tell
            if my uploadSheetCount() is not 0 then error "Unexpected sheet before native upload; no chooser was opened"
            my checkUploadDeadline()
            my checkUploadClipboard()
            tell application "Safari" to set initialResult to do JavaScript "\(initial)" in current tab of window id uploadWindowID
            if initialResult is "NOT_FOUND" then error "SB_UPLOAD_INPUT_NOT_FOUND"
            if initialResult is "INVALID_INPUT" then error "The element cannot take the file: --native needs an enabled <input type=file> that is not for folders"
            if initialResult is not "OK" then error "The file field could not be prepared for a native upload"
            set uploadInitialized to true
            my verifyUploadState()
            if my uploadSheetCount() is not 0 then error "Unexpected sheet before native upload; no chooser was opened"
            my verifyUploadState()
            set uploadOpened to true
            tell application "Safari" to set openResult to do JavaScript "\(open)" in current tab of window id uploadWindowID
            if openResult is not "OK" then set uploadOpened to false
            if openResult is not "OK" then error "The page or its file field changed before the file dialog was opened"

            repeat
                my verifyUploadState()
                -- The person can have cancelled it, or chosen the file, before it was seen here.
                set selectionResult to my readUploadCompletion()
                if selectionResult is not "PENDING" then my refuseUploadResult(selectionResult)
                set sheetCount to my uploadSheetCount()
                if sheetCount > 1 then error "Multiple native upload sheets appeared"
                if sheetCount is 1 then exit repeat
                delay 0.1
            end repeat
            my verifyUploadPanel()
            tell application "System Events" to tell process "Safari"
                set editMenus to menu bar items of menu bar 1 whose name is "Edit" or name is "編輯"
                if (count editMenus) is not 1 then error "A unique Edit menu is unavailable for native upload"
                set editItem to item 1 of editMenus
                if not (enabled of editItem) then error "Edit menu is disabled for native upload"
                my verifyUploadPanel()
                set uploadEditItem to editItem
                set uploadMenuTracking to true
                perform action "AXPress" of editItem
                -- Safari can fill the menu a moment after it opens. Nothing was pasted yet, so it is looked at again,
                -- for half a second at most, and only while the person has not gone elsewhere.
                repeat with menuLook from 1 to 10
                    set pasteItems to {}
                    try
                        set pasteItems to menu items of menu 1 of editItem whose name is "Paste" or name is "貼上"
                    end try
                    if (count pasteItems) > 1 then exit repeat
                    if (count pasteItems) is 1 then
                        if enabled of item 1 of pasteItems then exit repeat
                    end if
                    my verifyUploadMenuState()
                    if menuLook < 10 then delay 0.05
                end repeat
                if (count pasteItems) is not 1 then error "A unique Paste menu item is unavailable for native upload"
                set pasteItem to item 1 of pasteItems
                if not (enabled of pasteItem) then error "Paste is disabled for native upload"
                my verifyFreshUploadMenuState()
                set uploadPasted to true
                perform action "AXPress" of pasteItem
            end tell

            my checkUploadDeadline()
            my checkUploadClipboard()
            my closeOwnedUploadMenu()

            -- Paste can accept directly or leave an initial confirmation.
            -- Observe first. The dialog goes to the folder of the file and builds its list anew, and in that moment the
            -- selection cannot be read, or is still the old one. That is given a short time of its own (#169): nothing
            -- is pressed for it, and right before the press the selection must be the file.
            set uploadUnclearEnd to missing value
            repeat
                my verifyUploadCompletionTarget()
                set selectionResult to my readUploadCompletion()
                if selectionResult is "OK" then exit repeat
                if selectionResult is not "PENDING" then my refuseUploadResult(selectionResult)
                if my uploadSheetCount() > 0 then
                    my verifyUploadPanel()
                    set nativeSelection to my readUploadSelection()
                    my verifyUploadPanel()
                    if nativeSelection is "MATCH" then exit repeat
                    if nativeSelection is "PENDING" then
                        set uploadUnclearEnd to missing value
                    else if uploadUnclearEnd is missing value then
                        set uploadUnclearEnd to ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) + uploadUnclearLimit
                    else if ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) >= uploadUnclearEnd then
                        error "Native file selection is unavailable, ambiguous or does not match the requested file; no confirmation was sent"
                    end if
                end if
                my checkUploadDeadline()
                set selectionPause to uploadEndTime - ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)
                if selectionPause > 0.1 then set selectionPause to 0.1
                if selectionPause > 0 then
                    delay selectionPause
                end if
                my checkUploadDeadline()
            end repeat
            if selectionResult is not "OK" then
                -- The readiness read replaces the original first selection
                -- read. The second check immediately before AXPress remains.
                set confirmationTitle to my lookAt("button")
                if confirmationTitle is "NONE" then error "A unique named Open/Upload button is unavailable; no file confirmation was sent"
                if confirmationTitle is "DISABLED" then error "The named upload confirmation button is disabled; no confirmation was sent"
                -- Safari can stop for a moment in the middle of this, and the person can choose another file or go to another
                -- application in that time. So what is read from the selection on counts for two seconds, and the press itself
                -- looks at that. "OLD" and "UNREAD" say that nothing was pressed, so all of it is read again then.
                repeat with lastRound from 1 to 5
                    my verifyUploadPanel()
                    set lastRoundStart to ((current application's NSProcessInfo's processInfo()'s systemUptime()) as real)
                    set finalSelection to my readUploadSelection()
                    -- A look that used up its time was not answered: it says nothing about the selection.
                    set selectionUnread to finalSelection is "UNAVAILABLE" and (((current application's NSProcessInfo's processInfo()'s systemUptime()) as real) - lastRoundStart) >= uploadLookLimit
                    -- Delivery can arrive while the native read is in flight.
                    -- Keep window/tab ownership, but allow a delivered input to
                    -- be consumed before deciding whether another action is due.
                    my verifyUploadCompletionTarget()
                    if finalSelection is not "MATCH" and finalSelection is not "PENDING" and finalSelection is not "UNAVAILABLE" then error "Native upload selection guard refused; no confirmation was sent"
                    set selectionResult to my readUploadCompletion()
                    if selectionResult is not "OK" and selectionResult is not "PENDING" then my refuseUploadResult(selectionResult)
                    if selectionResult is "OK" then exit repeat
                    if not selectionUnread then
                        if finalSelection is not "MATCH" then error "Native file selection changed or could not be read before confirmation; no confirmation was sent"
                        -- Full owner validation belongs AFTER the final native
                        -- read, not twice before it. A receipt never authorizes
                        -- another press; only still-pending, still-owned input does.
                        my verifyUploadPanel()
                        my checkUploadDeadline()
                        my checkUploadClipboard()
                        -- The button is found again by this name, and the clock and the clipboard are looked at, right before the press.
                        set pressAnswer to (current application's SBNativeUploadBridge's pressButton:confirmationTitle readAt:lastRoundStart) as text
                        if pressAnswer is "PRESSED" then exit repeat
                        if pressAnswer is not "OLD" and pressAnswer is not "UNREAD" then error "Native upload confirmation guard refused; no confirmation was sent"
                    end if
                    if lastRound is 5 then
                        -- The time that is over, or a dialog that is gone, is the reason then.
                        my verifyUploadPanel()
                        my checkUploadDeadline()
                        error "Safari answered too slowly to be sure of the selected file; no confirmation was sent"
                    end if
                end repeat
            end if

            -- Nothing is pressed from here on, so the person may use the Mac again; only the answer of the page counts.
            repeat
                if selectionResult is "OK" then exit repeat
                my checkUploadDeadline()
                set selectionResult to my readUploadCompletion()
                if selectionResult is not "OK" then
                    if selectionResult is not "PENDING" then my refuseUploadResult(selectionResult)
                    if my uploadSheetState() is "open" then
                        set nestedSheet to false
                        try
                            set nestedSheet to my lookAt("nested") is "YES"
                        end try
                        if nestedSheet then error "Safari asks something in its file dialog; nothing further was pressed"
                    end if
                    delay 0.1
                end if
            end repeat
            my waitForUploadSheetToClose()
            my cleanupUploadPage()
        on error uploadError number uploadErrorNumber
            my cancelOwnedUploadMenu()
            set lastLook to "UNKNOWN"
            if uploadOpened then set lastLook to my lastLookAtUpload()
            if lastLook is "OK" then my waitForUploadSheetToClose()
            my cleanupUploadPage()
            if lastLook is "OK" then return "OK"
            -- What the check that failed saw was the dialog going away: what the page says of it is the better error.
            if lastLook is "CANCELLED" or lastLook starts with "MISMATCH" then my refuseUploadResult(lastLook)
            if uploadOpened and uploadErrorNumber is not \(deadlineOver) then
                set sheetState to my uploadSheetState()
                -- Only for what is not known. A page that is gone says nothing any more, also while its dialog is still
                -- closing. Before Paste the person can have chosen the file by hand, and then the dialog is gone.
                set pageIsSilent to lastLook is in {"OWNER_CHANGED", "INVALID_RECEIPT", "UNKNOWN"}
                if not uploadResultKnown and ((pageIsSilent and (uploadPasted or sheetState is not "open")) or (uploadPasted and lastLook is "PENDING" and sheetState is not "open")) then set uploadError to uploadError & "\(pageMayHaveTheFile)"
                if sheetState is not "none" then set uploadError to uploadError & "\(dialogMayBeOpen)"
            end if
            error uploadError number uploadErrorNumber
        end try
        """
    }
}
