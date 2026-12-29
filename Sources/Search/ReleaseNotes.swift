import SwiftUI

// Every version's notes, newest first: Settings \u203a About \u203a What's New\u2026
// (the card that used to open after an update was removed with the
// rest of WhatsNew.swift; the notes page stays).

enum ReleaseNotes {
    /// What a version brought, for Settings › About › What's New…
    struct Note {
        let version: String
        let date: String
        /// A sentence or two: what the version is about.
        let headline: String
        let new: [String]
        let better: [String]
        let fixed: [String]
    }

    /// Newest first.
    static let all: [Note] = [
        Note(
            version: "1.0.31", date: "28 December 2026",
            headline: "Keeper and Google Sheets work again, busy tabs cost far less, and your fixes.",
            new: [
                "A video that floats when you scroll past it, pages translated by themselves and a limit on the memory of open pages, off until you turn them on.",
                "Open on a finished download, and a key for the Extensions list.",
                "A line to drag through a floating video.",
                "Toggle Dark Mode in the View menu.",
            ],
            better: [
                "Less work for tabs that keep changing in the background, and for switching between many tabs.",
                "Tab icons that come as soon as the page names them.",
                "Split View opens and closes in one smooth move.",
            ],
            fixed: [
                "Keeper missing on websites since 1.0.30, and an error after every cell in Google Sheets.",
                "Search closing when a coding agent hung up before its answer.",
                "Bookmarks replaced by an old list from another device.",
                "Emails written on darkened pages going out in pale text.",
            ]
        ),
        Note(
            version: "1.0.30", date: "21 December 2026",
            headline: "An Arc-style sidebar, full screen in the window, your own sites in the side panel, and your fixes.",
            new: [
                "The Arc-style sidebar with Arc's address pill, off until you turn it on.",
                "Full screen in this window, Mission Control for peeks and the address bar in the page's colour, off until you turn them on.",
                "Your own sites in View › Side Panel, and a toolbar for the page beside it.",
                "History › Select, to remove several pages at once.",
            ],
            better: [
                "A redone Developer Mode bar, and an error page of its own for a page that never came.",
                "Less work and memory for the column with many tabs, groups and spaces.",
            ],
            fixed: [
                "Search stopping as it opened on macOS 15.0.",
                "Wallet extensions such as MetaMask not connecting on some sites.",
                "An extension's background staying stuck after it died.",
                "Search quitting when a page's file chooser went away without an answer.",
            ]
        ),
        Note(
            version: "1.0.29", date: "13 December 2026",
            headline: "The bookmarks bar back under the tabs across the top.",
            new: [],
            better: [],
            fixed: [
                "The bookmarks bar covering the tabs across the top and the window's buttons since 1.0.27.",
                "With only the site in the address bar, the site pushed right and cut off at the bar's end.",
            ]
        ),
        Note(
            version: "1.0.28", date: "9 December 2026",
            headline: "Search opens again on macOS 14 Sonoma, and your fixes.",
            new: [
                "⌘Return in ⌘T's field opens exactly what you typed, and the empty floating ⌘T menu starts on Open Blank Tab.",
                "View › Clear Site Data and Reload… clears the site you're on, after asking.",
                "⌘W closing grouped tabs in one press, off until you turn it on.",
            ],
            better: [
                "The + after the last space's button can be turned off.",
            ],
            fixed: [
                "Search stopping at launch on macOS 14 Sonoma since 1.0.25.",
                "⇧⌘B bookmarking the page under ⌘T's field instead of the address typed in it.",
                "Tab numbers covering pinned icons while you take a screenshot.",
            ]
        ),
        Note(
            version: "1.0.27", date: "9 December 2026",
            headline: "Split View laid out as in Arc, an address bar above the page, and your fixes.",
            new: [
                "Split View stacks pages one above the other too, up to four in any mix.",
                "View › Show Toolbar puts the address above the page, with only the site and a toolbar on each page of a split if you like.",
                "A + after the last space's button makes a new space, and a space's sign-ins can change after it is made.",
                "Auto-play offers Safari's three choices, and pop-unders are refused with Block Ads and Trackers on.",
                "File › Export History…, Clear History… for a time range, Bookmark All Tabs… and New Bookmark… for an address you type.",
                "⌘T after the tab you're on, one live page across windows, wrapping spaces, single-key navigation and more, each off until you turn it on.",
            ],
            better: [
                "Reload Page reloads every tab you picked, and Google Meet's mini window has Back to tab.",
                "Several coding agents can use Search at once.",
                "The window no longer lags as it zooms or goes full screen, and a swipe between spaces carries their colours with it.",
            ],
            fixed: [
                "Bookmark names emptied by opening the bookmark list.",
                "An extension set to All sites running its scripts many times over.",
                "LastPass and Proton Pass losing their sign-in.",
                "Developer Tools Full quitting Search on very large numbers, and an extension's shortcut stopping Search at launch.",
                "YouTube staying black where an ad was taken out.",
                "Google Sheets refusing edits with dark pages on.",
                "iCloud sync deleting a space made on the other Mac.",
                "A pinned Gmail showing another profile's unread count.",
            ]
        ),
        Note(
            version: "1.0.26", date: "6 December 2026",
            headline: "No more quitting on macOS 15, and your fixes.",
            new: [
                "Downloads are each profile's own, with a Save to folder for each profile.",
                "⌥⇧-click a tab in the background to put it to sleep without opening it.",
                "Always allow a meeting site to open its app, on the Open app question.",
                "A space's button dragged along its row puts the spaces in another order.",
                "Other spaces as dots and pins not opened since launch dimmed, each off until you turn it on.",
            ],
            better: [
                "A ring shows how far a swipe in the column has to go for a new space.",
                "A new space's card brings in its parts one after another.",
            ],
            fixed: [
                "Search quitting on macOS 15 as tabs opened, changed or had their address typed in, or as the last tab closed.",
                "Switching spaces hanging with an extension installed and many tabs or pins.",
                "Syncing through a folder stalling the window after a change.",
                "iCloud.com signing you out with a Hide My Email extension installed.",
                "An extension asking for the microphone or camera again at every open.",
                "Pinned extensions out of sight with the column as icons, and the Liquid Glass tab's rim.",
                "⌘Return in a tab's own address, and Escape on a New Tab opening a pin you closed.",
                "A light line down the column's edge beside dark pages.",
            ]
        ),
        Note(
            version: "1.0.25", date: "5 December 2026",
            headline: "Full screen that zooms in and out, a narrower column, calls marked on their tabs, and your fixes.",
            new: [
                "The column narrows to 120 points with its titles kept.",
                "A camera and a microphone on a tab in a call; a click on either pauses it.",
                "A word dragged onto the tabs is searched for, and a row dragged out of the column opens in a window of its own.",
                "⌘-click and ⇧⌘-click in History, and a bookmark's name and address edited in place.",
                "Close Tabs Above and Below, Keep Window on Top, and an eye beside a password you're adding.",
                "The menu bar over the page in full screen, previews of every tab on hover, new tabs that are private and your own page scripts, each off until you turn it on.",
            ],
            better: [
                "The window zooms into full screen and back out, in place of the crossfade.",
                "⌘D brings the tab's Back and Forward history along.",
                "Every space side by side has History and Archive in its tray.",
                "The New tab row sits on top with New tab position on Top.",
            ],
            fixed: [
                "Apps that extensions talk to, 1Password's among them, leaving copies running until Search crashed.",
                "An extension set to some sites taking gigabytes.",
                "Export as PDF stopping at the window's height on pages that scroll in a box.",
                "Your filters missing a site's subdomains, and a user script for …/docs/* missing …/docs/.",
                "A double-click on a small window's bar, and Split View's close buttons with the tabs across the top.",
                "Switching profiles in one window, and the field in the middle of the window off centre.",
                "A sign-in not offered for saving once its password was shown, and Apple Passwords accounts filed under a domain.",
                "An import from Zen that never finished.",
            ]
        ),
        Note(
            version: "1.0.24", date: "1 December 2026",
            headline: "Private windows, every space side by side, and your fixes.",
            new: [
                "Private tabs in a window of their own, and New Private Tab in the Dock's menu.",
                "Every space side by side, each a panel of its own.",
                "Go to a selected address from the right-click menu, Share… for a tab, and History › Clear… for a time range.",
                "File › Export Bookmarks…, folders of the sidebar's bookmarks opening in place, and Bookmark This Page in the right-click menu.",
                "Pinned extensions in your own order, or at the address as in Arc.",
                "⌘W closing the window with its last page, tab keys leaving out pinned tabs, a tab dropped onto another to split them, each off until you turn it on.",
                "Your own filters and site exceptions for Shield, and switching profiles from AppleScript.",
            ],
            better: [
                "A small window names the space it opens in, and can send its page to another.",
                "The ⌃Tab switcher has a × on its card and marks tabs in a call.",
                "Feeds and other XML files are drawn as a tree.",
                "Narrow to icons has its switch back, under Advanced.",
            ],
            fixed: [
                "A crash closing tabs still loading with ⌘W.",
                "Music in a tab behind another stopping between songs, and a paused player losing its place.",
                "Google Meet's mini window and calls freezing with the window covered.",
                "A tab waking signed out, and sound going on after the last window closed.",
                "Return sending a message while typing Chinese or Japanese on Threads.",
                "A small window pulling you off a full-screen app, and frames round pinned icons.",
                "Adding a passkey on sites that ask for attestation, and Bitwarden's popup cut short.",
                "An update that wouldn't install being downloaded every hour.",
            ]
        ),
        Note(
            version: "1.0.23", date: "29 November 2026",
            headline: "Signed in after a relaunch, your spaces and pins safer with iCloud, lighter scrolling and much faster agents.",
            new: [
                "The address bar can sit above the page with the tabs down a side, as in Chrome, in Settings › Appearance.",
                "Peek into folded pin folders, a pinned row's cross deleting the pin, a double-click beside the tabs acting as the title bar, and the loading line along the page's top, each off until you turn it on.",
                "Coding agents do a whole task in one call with run, wait only as long as a page takes and spend far fewer tokens.",
                "Sync with iCloud and Sync Macs through a folder can be on together, a Mac bridging the two.",
                "A pin's pale or dark icon sits on a small plate so it stands out on its square; an icon like X's keeps its own tile.",
                "Holding ⌃ shows each space's number, and a picture opened on its own sits on dark grey.",
            ],
            better: [
                "Settings are half as long. Most switches are built in now: what everyone wants simply works, with nothing to turn on. The rare ones wait under Advanced at the foot of each page, and Find a setting still finds every one and opens Advanced to show it.",
                "Taken out: the reading fill in the tab you're on, tabs giving when pressed, reading a site's Markdown copy, hiding the page behind the ⌘T field, a click on the tab editing its address only, the page bounce, and Home background's Wall painting and Stickers (set to one of them, it is Off; Solid colour, Gradient and Image are there).",
                "Scrolling costs less: the wheel is listened to only during a sideways swipe, the scroll position is noted ten times a second, and Glass no longer blurs behind the page.",
                "A site's certificate is checked off the main thread, so Gmail and YouTube no longer hold the window as they load.",
                "Stop trackers following you between sites is off unless you turn it on, as in Chrome; private tabs keep it.",
                "Suggestions lead with the page's title, and a tab in a group closes with one click.",
            ],
            fixed: [
                "Sites that keep your sign-in as a session cookie signing you out at every relaunch.",
                "Sync with iCloud emptying a Mac's pins or spaces after an empty or partial list from another device; spaces, pins and tabs are now also kept in backups.",
                "Pins not coming over with Sync with iCloud and spaces off.",
                "A full-screen video not coming back after a swipe, a click on its tab or ⌘1–⌘9.",
                "YouTube's Sponsored tiles and banners with Shield on, and the ad-blocker walls of YouMath and Chimica-online; ads on RaiPlay are blocked.",
                "A tab Coupert or another extension opens as pinned becoming one of your pins.",
                "Bookmarks from a big import never reaching the iPhone.",
                "Google Meet not finding your camera and microphone on a site you always allow.",
                "The Play key opening Music after a pause, and MetaMask stuck loading.",
                "Typing in Find a setting lagging, and ⌘V in Settings' fields.",
            ]
        ),
        Note(
            version: "1.0.22", date: "27 November 2026",
            headline: "Light with hundreds of tabs, and light at rest.",
            new: [
                "Google Meet's own mini window comes along when you leave a call's tab, as in Chrome, with your camera, microphone and background blur still working. On; Settings › Videos turns it off.",
                "Bring Things Over brings Dia's, Ardia's and Yab's spaces, with their pins, folders and profiles.",
                "Site chips under a new tab's address field, to add, edit and move right there, in Settings › Tabs.",
                "Previews of pinned tabs on hover, and a speaker on a pinned square whose page plays sound.",
                "Screenshots in Downloads, captures copied only, moving and resizing with Hide Elements, controls over a page in Split View, animated downloads and a click to rename the tab you're on, each off until you turn it on.",
                "Developer Mode for local sites, Hide Elements taking every element like the one you point at, File › Export Spaces… and Paste and Go.",
            ],
            better: [
                "400 tabs stay light and fast: closing a tab, opening one, picking a pin and switching spaces take a fraction of the time, and the column scrolls without a stall.",
                "At rest Search runs as one process in about 42 MB, where 1.0.21 took 66 MB in 3, and many tabs take less memory.",
                "Tabs and pins show the site's icon by default instead of a letter.",
                "Tabs you aren't looking at load a few at a time, so reloading many no longer stalls the window.",
                "Following a link or sending a form costs the window less with many tabs.",
                "Sync with iCloud always says why it isn't syncing.",
            ],
            fixed: [
                "Darken pages turning pages near black with their borders gone; pages are darkened in their own colours again.",
                "A site that couldn't be found for a moment, as the Wi-Fi changes or a VPN comes up: it is tried again and loads by itself.",
                "ClickUp Brain not starting, and pages reloading in a loop with the Fabric clipper.",
                "A Downloads folder macOS keeps Search out of failing every download; Search now asks where to save, once.",
                "A click on the tab you're on closing it with Icons only.",
                "OneDrive's and SharePoint's Open in desktop app not opening Word or Excel.",
                "A page handed off from your iPhone closing the window's tabs.",
                "A full-screen video missing from Discord's, Zoom's and Meet's screen-share pickers.",
                "Sign in with Apple closing its own tab on sites that come back by redirects.",
                "The hidden sidebar coming out halfway through a drag along the left edge.",
                "What's playing showing only the newest of several tabs playing out of sight.",
                "Deleting a profile whose spaces were never opened crashing Search.",
            ]
        ),
        Note(
            version: "1.0.21", date: "25 November 2026",
            headline: "Your fixes, from NordPass to YouTube's sign-in.",
            new: [
                "Backspace can go back a page, and ⇧⌫ forward, when you aren't typing, in Settings › Keyboard & Mouse.",
                "The page can be hidden behind ⌘T's and ⌘L's field, over a plain ground, in Settings › Spaces & Pins.",
                "Return can take the top suggestion as you type, as in Arc's command bar, in Settings › Browsing.",
            ],
            better: [
                "Hide Elements names exactly what you picked, so on later visits it hides that one thing, not everything that looks like it, and it goes at once from every open page of the site.",
                "A slept tab wakes where you were in a page that scrolls inside itself, as a long Google Doc does.",
                "A column folded with ⌘S comes out when the pointer is flung past the window's side.",
                "Zen's open tabs come into the space of their Zen space's name, and come at all when Zen keeps them only in its own file.",
                "Darken pages keeps pictures drawn in SVG as they are, and leaves Google Docs, Sheets and Slides as they are.",
                "Extensions that ask for chrome.identity.AccountStatus find it, as Fathom AI Note Taker does before every request.",
                "A download with nothing coming in says Stalled, and the Downloads list keeps each row's buttons under its text and fades at its head once scrolled.",
                "Closing tabs across the top one after another: the next tab's cross comes to where the last one was.",
                "When Apple Passwords asks for its code again, the log says why the last pairing ended, and the log says why an extension's connection to its app on the Mac closed.",
            ],
            fixed: [
                "NordPass freezing, its popup an empty dark box.",
                "YouTube signing you out every few weeks when you mostly watch: the floating video's and the sidebar player's controls now count as using the site.",
                "Saved passwords and passkeys not showing in a site's sized pop-up window, as Gmail's Add another account opens.",
                "Saved passwords not offered in sign-ins that mark every box as new, as some crew portals do.",
                "A page closing itself in a small window leaving the window open.",
                "An extension update waiting for your OK being dropped while Search was in the background; it now shows in Settings › Extensions.",
                "A pinned tab's Site Information… doing nothing on the pin you were on, one put down with ⌘W, pins brought back at launch, and in the column of icons.",
                "Arc's spaces brought over staying empty until Spaces was turned off and on.",
                "With profiles in one window, a space's name popping up on nearly every profile switch.",
                "Two Macs set up one from the other with Migration Assistant sharing one sync id and taking each other's tabs for their own.",
                "The floating video's return arrow bringing forward another window instead of the video's own.",
                "With Liquid Glass, the buttons beside the tabs and a tab's letter fading into what is behind the window, and the glass not following the tab when the column scrolls.",
                "An extension's new tab opening as an empty page instead of ⌘T's blank tab, and the home background drawn past the window's rounded corners.",
                "LOCALHOST and other local names typed in capitals not opening over HTTP.",
            ]
        ),
        Note(
            version: "1.0.20", date: "24 November 2026",
            headline: "Your fixes, from the Dock to extension popups.",
            new: [
                "Sync with iCloud carries your tab groups with your open tabs: on another Mac, History › Tabs on Your Other Devices lists them by group, with Open All in Tab Group.",
                "Links from pinned tabs can open in a tab of their own, in Settings › Spaces & Pins.",
                "Keep the window when its last tab closes: ⌘W on the last, empty tab leaves it there, as in Arc, in Settings › Tabs.",
                "Clicking the tab you're on can keep its name while the address bar is shown, in Settings › Tabs.",
                "A pinned row taken away from its page goes back with a click on its icon, as in Arc.",
                "Several picked tabs move together into a pin folder or a group, and ⌘Z puts them back in one step.",
                "A coding agent using Search shows as a card at the foot of the sidebar with Stop, like \"Update ready\".",
                "Scroll bars that fade once scrolling stops, even with a mouse, in Settings › Appearance › Window.",
                "Drag a finished download out of the Downloads list as its file, onto a page or into the Finder.",
                "Send links to a space: links from other apps that match none of your sites can go to a space you pick.",
                "A peek can share your screen, so Google Meet's Present now works from a pinned Calendar or Gmail.",
                "vnc://, ssh:// and other apps' addresses typed in the field open in their app.",
                "Space and the arrow keys play, pause and seek a clicked video, in Settings › Videos.",
                "When an update is ready, \"Update ready\" and Restart show at the foot of the sidebar, or as a pill by the tabs. On, in Settings › About.",
                "Developer Tools Lite (Lighthouse, Recorder, device toolbar) and Developer Tools Full (Chrome-style panels docked beside the page): optional downloads in Settings › About › Developer. Web Inspector stays the default.",
                "Pinned tabs have Site Information… in their right-click menu, so a pinned site's ad blocking and other settings can be changed.",
                "The bookmarks bar can show only on new tabs, in Settings › Appearance › Tabs.",
                "A custom search engine can have a suggestions address, in Settings › Browsing › Search with.",
            ],
            better: [
                "Settings is easier to find your way in: Sync and other devices, and Closing and switching, have groups of their own, and the two syncs say how they differ.",
                "⌘S with the page as a card: the page, the column and the window's buttons slide together, the page and the side panel edge to edge once folded, and the column brought out over it floats as a rounded card.",
                "Go to a tab that has the page works without small windows too.",
                "Find on Page finds text inside pages' own components, as on Reddit and MSN.",
                "Extension popups take their content's size and follow it, growing and shrinking.",
                "With AdGuard, Search no longer compiles its rules twice at every launch.",
                "A saved password is offered in the email box of more sign-ins.",
                "Hidden on This Site… lets a restored row go at once, and can be moved.",
                "A space's Colour… previews the colour as the window will wear it.",
            ],
            fixed: [
                "⇧⌘B with the Bookmarks button hidden now says \"Bookmarked\" or \"Already a bookmark\".",
                "The small window from the address field from any app opening behind the app you were in.",
                "The Dock icon doing nothing while the floating video was up, and the first window missing from the Window menu.",
                "A page that fails to load showing the page it was leaving in the field: it now shows and copies the address that failed.",
                "⌘T, ⌘W, ⌘L and the other ⌘ shortcuts with the Dvorak – QWERTY ⌘ layout following the Dvorak letters.",
                "⌘T's and ⌘L's field in the middle of the window not taking the keys.",
                "⌘T's and ⌘L's field losing the keys as it finished opening, on macOS 27.",
                "⌘W going round between a pin and a new tab, and closing a pin not going back to the pin before it.",
                "A closed tab's page process left spinning a core.",
                "An extension's popup sent without its window's sign-ins, extension pages in quirks mode, and the extensions list closing as it opened.",
                "A menu along the page's edge opening under the folded sidebar, and a tab dragged along the hidden sidebar opening Split View.",
                "Settings › Themes in a narrow window, scroll bars on Search's own pages, the sidebar's foot buttons and long tab titles.",
            ]
        ),
        Note(
            version: "1.0.19", date: "23 November 2026",
            headline: "Your fixes, and more of Arc's ways.",
            new: [
                "Set Up Like Arc turns on Arc's newer habits too, and is offered on the welcome and after an Arc import.",
                "Search › What's New… brings this card back.",
                "File › Open File…, Paste and Match Style, Open Link in Private Tab, Open Image in Split View and New Tab in Group.",
                "A » at the end of the bookmarks bar for what doesn't fit, icons only if you like, and a middle-click or ⌘-click on a folder opens all of it.",
                "Touch ID before a saved password is filled, in Settings › Passwords.",
                "Unread counts on pinned tabs, and every site's camera, microphone, location and notification choice listed in Settings › Privacy.",
                "Keys of your own for the next and previous space and for each profile, in Settings › Keyboard & Mouse › Shortcuts.",
                "Hide back, forward, reload and the buttons under the sidebar, one by one, in Settings › Appearance.",
                "Safari extensions that came inside your apps, in Settings › Extensions, off until you turn it on.",
            ],
            better: [
                "uBlock Origin Lite blocks from the first second after launch.",
                "Extensions from the Chrome Web Store get the update a new install would, and a failed check is tried again within the hour.",
                "Saved passwords are offered in more sign-in pages, and filled more safely.",
                "Escape in the window's full screen goes to the page, as in Safari.",
                "With Float the video when you switch apps, the video waits until the window is out of sight.",
                "Continue Anyway trusts only the certificate you saw.",
                "Extension managers see your installed extensions (chrome.management).",
            ],
            fixed: [
                "uBlock Origin's popup, Readwise Highlighter, Raindrop.io's sign-in, Zotero Connector and Claude's side panel.",
                "A sideways swipe in Google Sheets, or a fast scroll, going back a page.",
                "Two rows of window buttons in split screen, and the full-screen bar taller than Safari's.",
                "A video left in full screen coming back white, and YouTube opening as a download.",
                "The Liquid Glass tab hard to see in light mode, and the side panel's white flash.",
                "A beachball in a window full of tabs when the address field took the keyboard.",
                "Enhancer for YouTube's buttons showing four times, and the extensions list closing at once in the screen's corner.",
                "Picture in picture's return button across spaces, a narrowed sidebar's rows, and a tab's renamed title sticking.",
            ]
        ),
        Note(
            version: "1.0.18", date: "22 November 2026",
            headline: "Sync on from the start, news by email, and your fixes.",
            new: [
                "Sync with iCloud and Handoff are on for a new install, with both switches on the welcome's first page.",
                "News by email and the Search for iPhone beta: leave your email on this card, in the welcome or in Settings › About.",
                "A sidebar button beside the window's buttons, and a sidebar that narrows to icons. Settings › Appearance › Tabs.",
            ],
            better: [
                "⌘S is smooth again with several spaces and the column made icons only.",
                "With the tabs across the top, an open group shows where it starts and ends.",
                "Buttons say the key you set for them in Settings › Shortcuts.",
            ],
            fixed: [
                "In full screen, the menu bar no longer comes down over the tabs.",
                "Selecting text in a field at the very top of a page, and Rename on a pinned square.",
                "Asking to save a password nobody typed, and YouTube previews floating as a video.",
                "Windows coming back twice, sites at .local names, and tabs showing a lone \u{2026}.",
            ]
        ),
        Note(
            version: "1.0.17", date: "22 November 2026",
            headline: "Spaces from Zen, more browsers to come from, and your fixes.",
            new: [
                "Coming from Zen brings its spaces, pins and folders, and open tabs come over from Firefox and Zen.",
                "Eleven more browsers to come from, and Safari directly when macOS allows it.",
                "Themes for the blank tab, your Home bookmarks as tiles, and ⌘T finding your open tabs. Settings › Themes and Settings › Tabs.",
                "A split pinned as a split, one button per space, and Try HTTPS first. Settings › Spaces & Pins and Settings › Privacy.",
            ],
            better: [
                "⌘S slides the column smoothly again, as in 1.0.15.",
                "Any space can be deleted, the first one included, and profiles can be put in any order.",
                "A bookmarks folder of thousands opens at once.",
            ],
            fixed: [
                "Pinned-row folders syncing between Macs, and the history of signed-out spaces.",
                "YouTube videos held at 0:00, YouTube Music's floating player, and Reddit's promoted posts.",
                "Client certificates for company sign-ins, security keys with passkeys off, and games locking the pointer.",
                "Stylus, Monarch Money, Floccus, Similarweb and Brandsearch.",
            ]
        ),
        Note(
            version: "1.0.16", date: "20 November 2026",
            headline: "Sync with your iPhone, Handoff, and two days of your fixes.",
            new: [
                "Sync with iCloud: open tabs, pins, spaces and bookmarks with Search on iPhone, in public beta. Settings › General.",
                "Handoff of the page in front to your iPhone and iPad. Settings › General.",
                "The address bar always in sight, a glass window, and buttons at the top. Settings › Appearance.",
                "Choose the space a link from another app opens in. Settings › Spaces & Pins.",
            ],
            better: [
                "Switching spaces is about three times quicker with many tabs.",
                "The accounts under a sign-in box answer ↓, ↑ and Return.",
                "A sideways scroll in Google Sheets scrolls the sheet instead of going back.",
            ],
            fixed: [
                "Swish and other window managers moving the window, and ⌃⌘F.",
                "Teams' Shared tab, PDFs that stopped zooming, and Zotero Connector.",
                "⌘S forgetting the hidden column, and spelling corrected with correction off.",
                "A crash on macOS 27.2.",
            ]
        ),
        Note(
            version: "1.0.15", date: "18 November 2026",
            headline: "Space gradients, extensions that work, coding agents, and a day of your fixes.",
            new: [
                "A gradient or a stronger colour for a space. The space's menu › Colour….",
                "The same tabs in every window. Settings › Tabs.",
                "⌘1–⌘9 switch spaces, as in Arc. Settings › Spaces & Pins.",
                "Email links open in Gmail, Outlook.com, Fastmail or Proton Mail. Settings › General.",
                "Choose where each extension runs: all sites, some, or on click. Settings › Extensions.",
                "Claude Code or Codex can browse in tabs of their own while you watch. Settings › About › Developer.",
            ],
            better: [
                "Pages load faster with extensions on.",
                "Spread two fingers on a peek to open it as a tab.",
                "A right-click anywhere in the tab column has a menu.",
            ],
            fixed: [
                "Eagle, Cosmos, Raindrop.io, Language Reactor and Voice-over-Translation.",
                "Signing in to X with passkeys off, and 1Password passkeys.",
                "Claude's side panel once signed in.",
                "Extensions reopening their welcome tab at every launch.",
            ]
        ),
        Note(
            version: "1.0.14", date: "17 November 2026",
            headline: "Live folders, your own style for a site, space colours on the window, and your fixes.",
            new: [
                "Live folders: a folder in the pinned rows that fills itself from a feed. Right-click a pinned row › New Live Folder….",
                "Your own CSS for a site, as Arc's Boosts. Turn it on in Settings › Browsing.",
                "Keep the page as a card in full screen. Settings › Appearance › Window.",
                "⌘-click on a pin opens a new tab, as in Arc. Settings › Spaces & Pins.",
            ],
            better: [
                "A space with a colour gives the window a faint wash of it.",
            ],
            fixed: [
                "⌘1–⌘9 counting a group's closed tabs.",
                "⌫ leaving the page you were typing in.",
                "Extension popups that open themselves, such as Inoreader's.",
            ]
        ),
        Note(
            version: "1.0.13", date: "17 November 2026",
            headline: "Folders in pinned rows, Split View with four pages, sync between your Macs, and your fixes.",
            new: [
                "Sync your spaces, pins, bookmarks and a few settings between your Macs, through a folder they share. Settings › General.",
                "Folders in pinned rows, as in Arc. Settings › Spaces & Pins.",
                "Capture… in the View menu: a picture of part of a page, or all of it.",
                "Commands in the address field, as Arc's Command Bar.",
                "History › Archived Tabs: the tabs Search closed by itself, for 30 days.",
                "A colour for each space, from the space's menu.",
                "The address field from any app, with a key of your own. Settings › Keyboard & Mouse.",
            ],
            better: [
                "Split View holds up to four pages.",
                "Switching tabs shows the page sooner.",
                "A new install starts with the tabs down the side, and links from other apps in a small window.",
            ],
            fixed: [
                "⌘T opening its page in a group, from an empty tab left there.",
                "A window opened with ⌘N that the menus didn't act on.",
                "Control Panel for YouTube not saving its switches.",
                "The floating video coming back small in its tab.",
                "A link from another app bringing up the browser's window beside its small one.",
            ]
        ),
        Note(
            version: "1.0.12", date: "9 November 2026",
            headline: "Your contact details in forms, a tab dragged across the top again, and your fixes.",
            new: [
                "Your card in Contacts under a box for your name, email, phone or address, as in Safari. Turn it on in Settings › Passwords.",
                "Open All in New Tabs at the foot of each folder in the Bookmarks menu.",
            ],
            better: [
                "A tab carried off its row or column goes with the pointer.",
                "Pages with many frames load quicker with extensions such as 1Password.",
            ],
            fixed: [
                "A tab across the top that couldn't be dragged, moving the window instead, with Tabs give when pressed on.",
            ]
        ),
        Note(
            version: "1.0.11", date: "9 November 2026",
            headline: "Send links to a space, a proxy for the whole browser, a quicker window with many tabs, and your fixes.",
            new: [
                "Send links to a space, as in Arc: the sites you choose open in their space, in Settings › Spaces & Pins or a tab's right-click menu.",
                "An HTTP or SOCKS5 proxy for the whole browser, in Settings › Privacy.",
                "Bring Things Over can bring the tabs Helium, Chrome or another Chromium browser has open, with their groups.",
                "⌥-click a tab to put it beside the page in Split View.",
                "Replace a pin's page with the one it shows, from the pin's right-click menu.",
            ],
            better: [
                "Typing in the address field and swiping between spaces stay quick with many tabs open.",
                "Your site shortcuts are offered as you type, like the built-in sites.",
                "The tab column has no scroll bar, as the tabs across the top.",
                "Show how far you've read is off unless you turn it on.",
                "Passkeys and saved passwords are handled more carefully, and the sites you sign in to stay out of the Mac's log.",
            ],
            fixed: [
                "⌘-click opening a link in the same tab on some shops.",
                "The floating video flickering as it pops out of the page.",
                "Closing a window right after using it taking away its space's pins.",
                "And more, from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.10", date: "8 November 2026",
            headline: "Site permissions in the site card, Claude in Chrome can act in Search, ⇧⌘T brings tabs back as they were, and your fixes.",
            new: [
                "Site Permissions in the site card: camera, microphone, location and notifications, each Ask, Allow or Block.",
                "Codes from Apple's Passwords app under the box that asks for one.",
                "Choose the language pages are translated into, in Settings › Browsing.",
                "Shift-Return searches with a second engine, if you pick one in Settings › Browsing.",
                "Copy Address in a download's right-click menu.",
                "With a site put in the address field with Tab, what you searched there before, read from this Mac only.",
            ],
            better: [
                "The address field says where Return goes, and the key that raised it puts it away.",
                "⇧⌘T brings a tab back with its Back and Forward, and brings back Settings, History and the other pages of Search.",
                "Turning the blocker off for one site is a switch in the site's card.",
                "With Tabs show: Letters, a tab's letter is beside its title.",
                "⌘S slides the column at once, and keeping a bookmark no longer stalls a window with many tabs.",
                "Dragging one of several selected tabs carries them all.",
                "A space's downloads folder is one Downloads submenu in its menu.",
            ],
            fixed: [
                "Claude in Chrome's actions, which all failed with \"No tabs to group\".",
                "Discord signing you out when reloaded with the column out.",
                "A video on a TV or second display floating out when you work in another app on this screen.",
                "A tab carried past another or a Split View pair drifting away from the pointer.",
                "A closed tab's video or music playing on in the background.",
                "uBlock Origin Lite leaving GitLab and similar pages half-drawn.",
                "A waking tab shown zoomed in, and a window stuck after a video's full screen.",
                "And many more, most from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.9", date: "4 November 2026",
            headline: "Claude in the side panel, profiles in one window, and your fixes.",
            new: [
                "Profiles in one window, as in Arc, if you turn it on in Settings › Spaces & Pins.",
                "Downloads can open floating by its button, or in the side panel.",
                "Delete in a pin's right-click menu.",
            ],
            better: [
                "Claude in Chrome's side panel is signed in when your tabs are.",
                "Address suggestions match words anywhere in a page's title and forgive typos.",
                "⌘R reloads the page in a peek, and a link's menu starts with Open Link in New Tab.",
                "A video floats when you switch spaces, if automatic floating is on.",
            ],
            fixed: [
                "Copy Image copies at once, where a big picture took up to a minute.",
                "Google Docs and Sheets are sharp on macOS 26.3 and earlier.",
                "A pin no longer stays stuck mid-drag, and a page no longer stays shifted after a swipe back.",
                "A page that keeps crashing stops reloading itself and says so.",
                "And many more, most from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.8", date: "2 November 2026",
            headline: "Your fixes, by the dozen, and a few small things.",
            new: [
                "Open Link in Split View, in a link's right-click menu.",
                "Close Tabs Below, beside Close Other Tabs.",
                "File › Save Page As… keeps a page as one web archive.",
                "Closing a tab can take you back to the one you were on before, if you turn it on.",
            ],
            better: [
                "Bookmarks in the address field as you type, by name or address.",
                "Links opened behind a page go after it in the order you clicked them.",
                "⌘W closes every tab picked in the column; a tab in a group is put away rather than closed.",
                "Closing the last window lets its pages sleep, as Safari and Chrome do.",
            ],
            fixed: [
                "Typing in a new tab no longer stops with a beep after the first letters.",
                "The page under a peek no longer reacts to the pointer.",
                "1Password no longer quits Search on macOS 15; Claude's and ChatGPT's side panels and Vimium C work again.",
                "Picture in picture's button takes you back to the video, and a paused full-screen video takes clicks.",
                "And many more, most from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.7", date: "25 October 2026",
            headline: "Settings as a page, profiles, page translation, Apple Passwords and YouTube without ads.",
            new: [
                "Settings, History, Downloads, Bookmarks and Passwords open as pages in tabs of their own; Settings is sorted into sections with ⌘F to find a setting.",
                "Profiles: each keeps its own spaces, sign-ins, history and bookmarks, one per window.",
                "Translate a page on your Mac, from its right-click menu; nothing is sent anywhere.",
                "Your passwords from Apple's Passwords app, under the sign-in field.",
                "Shield blocks YouTube's ads.",
                "The tab you're on shows its site; plain http and look-alike names always show.",
                "A site in the side panel, a column of icons only, ask before quitting, tab numbers while ⌘ is held.",
                "Copy Clean Link, Fold All Groups, Move Group to Space, ⌃Tab on a key of your own, Open 2 Tabs in Split View.",
            ],
            better: [
                "Fewer switches: Split View, tab groups and more are simply there; pins keep their site by default.",
                "Drag tabs onto the pins and pins back among the tabs; small handles on the edges you resize.",
                "A call keeps its camera and sound when you switch tabs.",
                "Reading mode keeps pictures and charts and follows light and dark.",
            ],
            fixed: [
                "Saved accounts show under the sign-in field again, and only in real sign-in fields.",
                "Sites you allow get your location; links to other folders' files open.",
                "Norma's and other extensions' block pages show; an extension's rules no longer blank pages.",
                "And many more, most from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.6", date: "24 October 2026",
            headline: "A side panel, blocked pop-ups you can open, and a month of your fixes. What's new is off until you turn it on, and the card after the update offers it.",
            new: [
                "An extension's side panel, as in Chrome: Claude's, ChatGPT's or Sider's panel opens beside the page instead of in a tab.",
                "A pop-up refused because no click asked for it says so beside the tab's title, with Open and Always Allow, as in Safari.",
                "Suggestions from your search engine as you type, never from a private tab.",
                "Extensions in private tabs, each with its own switch in Settings › Extensions.",
                "Pins go back home and keep their site, with links elsewhere in a peek; pins can sit above every space.",
                "Tabs can close themselves after a while, and chosen sites can stay awake.",
                "⇧⌘W closes the window, the mouse's side buttons change space, and media keys reach the page.",
                "New tabs at the top or the bottom, a floating ⌘T, roomier tabs, and light pages darkened in dark mode.",
                "Select several tabs with ⌘- or ⇧-click, export a page as a PDF, and Open With from the Finder.",
            ],
            better: [
                "The page as a card can be turned off, and full screen goes edge to edge.",
                "Leaving a video's full screen happens in one move.",
                "Pins in spaces you aren't in sleep and give their memory back.",
                "A bookmark opens in a tab of its own, never in a pin's place.",
                "Claude in Chrome signs in, and signs in again quietly each time Search starts.",
                "Stylus and Vimium C work.",
            ],
            fixed: [
                "A pop-up rewritten by the page that opened it is no longer offered that site's saved passwords.",
                "Sites you allow to know your location get it.",
                "Start with a fresh window keeps your tab groups and named tabs.",
                "A Gmail link opens one tab, not two.",
                "A video file opened as a page plays.",
                "Links between files on your Mac open, and links in AI chats' answers too.",
                "Saved accounts show with Split View on.",
                "Dragging a tab across the top moves the tab, not the window.",
                "And many more, most from your messages and pull requests.",
            ]
        ),
        Note(
            version: "1.0.5", date: "14 October 2026",
            headline: "Split View, pinned rows, notifications and screen recorders. What's new is off until you turn it on, and the card after the update offers it.",
            new: [
                "With the tabs down the side, the page sits in the window as a card, a little apart from the column.",
                "Split View: two tabs side by side. Drag a tab to the left or right edge of a page, choose Open in Split View in its menu, or press ⌥⌘N.",
                "Pinned rows, as in Arc: a pin can be a row with its name, under the squares, and Clear closes the tabs below.",
                "Websites can send notifications and ask for your location, as in Safari, site by site.",
                "Loom and other screen recorders work: macOS asks what to share each time, and a pill says who is recording, with Stop.",
                "Search a site straight from the address field, as in Arc: type its name, then Tab.",
                "Passkeys show under the sign-in field, beside your saved passwords.",
                "Sign-ins that ask for your name first, or for a password alone, offer your saved accounts too.",
                "Your Mac's text replacements work in pages, and Edit › Substitutions turns them, smart quotes and smart dashes on or off.",
                "Find says “3 of 17”, paints every match, and can match case or whole words.",
                "Downloads pause and resume.",
                "Open Link in New Tab leaves you where you are; hold ⌥ to go to it.",
                "Search can start with a fresh window: your pinned tabs, tab groups and named tabs, and none of last time's others.",
                "Intel Macs get a download of their own.",
            ],
            better: [
                "Search is built for size, so all of this fits in 6.8 MB, and pages that change all the time, like a chat writing its answer, stay quick.",
                "An extension's popup window opens as a small window, as in Chrome: a password manager's vault, a sign-in.",
                "Esc closes a new tab you haven't used, and words typed into a new tab wait for you.",
                "Tampermonkey installs scripts from a link, and SingleFile saves pages again.",
                "Close Group in a tab group's menu, and one ⇧⌘T brings the whole group back.",
                "Don't Float Videos Here, in a site's card.",
                "Bringing Arc over keeps its shape: pinned pages as pinned rows, its folders as named tab groups.",
                "Too many pinned extensions no longer push the column off screen.",
                "Empty a bookmark's name and it is its icon alone on the bookmarks bar.",
            ],
            fixed: [
                "A live video, on X and elsewhere, no longer jumps every few seconds.",
                "A site's icon follows the page: GitHub's in the dark, a chat's unread count, and each port of localhost its own.",
                "Pins brought over from Arc wear their icons straight away.",
                "The tabs come back after a video's full screen.",
                "A folder in the bookmarks list opens whole.",
                "Signing in with a passkey works on GitHub again.",
                "Bitwarden's passkey window, its sync and its narrow popup.",
                "Keys in games no longer make the Mac beep.",
                "History keeps localhost:3000 and localhost:4000 apart.",
                "Copy Image works on WhatsApp Web's photos.",
                "Signing in to Claude's extension finishes on claude.ai.",
                "The Bookmarks menu keeps its bookmarks while a tab's title keeps changing.",
                "Popovers keep their rounded corners on macOS 15.",
                "Security hardening from a third careful private report, and many smaller fixes.",
            ]
        ),
        Note(
            version: "1.0.4", date: "27 September 2026",
            headline: "Several windows, and a lot to discover. Most of what's new is off until you turn it on, and the card after the update offers it.",
            new: [
                "Several windows. ⌘N opens one with its own tabs; drag a tab out of the row, or use Move to Window in its menu, and it moves with its page as it is. Pinned tabs are the same in every window.",
                "Tab groups, and a sidebar on the right.",
                "⌃Tab shows your recent tabs as pictures, the last one first: a quick ⌃Tab goes back to the tab you were on.",
                "Your own keyboard shortcuts, in Settings › Shortcuts.",
                "Downloads show while they happen: a small circle fills beside the other buttons, and the Finder and the Dock show the progress too. The button can stay there for good.",
                "Bring things over from Firefox, Zen, Helium, Comet, Opera, Chrome's other channels and Arc, its spaces and pinned tabs included, or from an exported file.",
                "Site shortcuts: a word of your own before a search sends it to that site, like yt cats to YouTube.",
                "Bookmarks in the order you choose, folders of your own, and a card to name a bookmark as you add it.",
                "Videos can wait for a click, and every site can start at a zoom of your choice.",
                "A double-click on a pinned tab takes it back to the page it was pinned at.",
                "Hold a back or forward swipe to pick a page from history.",
            ],
            better: [
                "Scrolling asks far less of the window, and a tab still loading no longer keeps the Mac busy.",
                "Where links go, peeking at a link with a shift-click, and flicking the floating video to a corner are now on.",
                "Tab managers and other extensions see every tab, in every window.",
                "Window › Move & Resize and the Mac's tiling work with Search's window.",
                "⌘K always opens the list of your tabs, whatever the page.",
            ],
            fixed: [
                "⌘← and ⌘→ go back and forward again.",
                "Links from Notion and other apps bring Search to the front.",
                "Addresses a dev server prints, like 0.0.0.0:3000, open.",
                "The tabs you had at quit are the ones that come back.",
                "The × closes a tab in the tab bar folded away with ⌘S.",
                "1Password, Bitwarden, NordPass, Passbolt, iCloud Passwords and the Claude extension each get their fixes.",
                "And many smaller fixes.",
            ]
        ),
        Note(
            version: "1.0.3", date: "24 September 2026",
            headline: "Security, and the mouse wheel.",
            new: [
                "Copying a saved password asks for Touch ID.",
            ],
            better: [
                "A mouse wheel scrolls smoothly again on x.com and pages like it.",
                "History opens at once.",
                "Music keeps playing when you switch spaces.",
                "Pop-ups need a click.",
            ],
            fixed: [
                "The holes found in this week's reviews: an extension could read files outside its own folder, and a page or an ad could open another app without asking.",
                "Bitwarden signs in to a self-hosted server, and extension popups hear what changes while they're open.",
                "A link from Mail brings Search to the front, and a full-screen video no longer goes black.",
                "Your extensions may each ask once more for their permissions at their next update.",
            ]
        ),
        Note(
            version: "1.0.2", date: "24 September 2026",
            headline: "Passkeys, password managers and Google.",
            new: [
                "A site's passkey button brings up the Mac's own passkey sheet: Touch ID, your iPhone, a security key.",
                "Search can be the Mac's default browser.",
                "Each off until you turn it on in Settings: a bookmarks bar, a peek at a link with a shift-click, the video that follows you to another app, pages at 120 Hz, and where a link goes.",
                "Mute a tab, share a page, copy a link as Markdown, the mouse's back and forward buttons, and spaces in the bar across the top.",
            ],
            better: [
                "Faster to open, and new tabs in about 10 ms.",
                "Pages see nothing of Search that Safari doesn't show them, and a saved password is offered only on its own site.",
            ],
            fixed: [
                "1Password, Bitwarden and Proton Pass.",
                "If passkeys still fail after the update, restart your Mac once.",
            ]
        ),
        Note(
            version: "1.0.1", date: "23 September 2026",
            headline: "The first update, made of a day of your replies and pull requests.",
            new: [
                "Each off until you turn it on in Settings: Spaces, a sidebar that hides until the pointer reaches the edge, and the search engine of your choice.",
                "⌘S folds the sidebar away, a middle-click closes a tab, a tab can be renamed, and the Web Inspector is in the View menu.",
            ],
            better: [],
            fixed: [
                "Search opens again on macOS 14.",
                "Signing in to Google no longer reloads the page over and over with iCloud Passwords installed.",
                "⌘1–⌘9 on every keyboard layout, Tab between a form's fields, dragging tabs, a double-click along the top to fill the screen, and the Mac's beep while typing.",
            ]
        ),
        Note(
            version: "1.0", date: "23 September 2026",
            headline: "The first version. A browser for the Mac with nothing in the way.",
            new: [
                "Tabs in a row or down the side, pinned tabs that keep their place, and one field for addresses and searches.",
                "Ads blocked before they load; passwords and passkeys in your keychain.",
                "Anything on a page can be hidden; articles open in a reading mode and videos float.",
                "Chrome extensions from the Chrome Web Store, on macOS 15.4 or later.",
                "Tabs you haven't looked at for half an hour sleep and give their memory back.",
                "It runs on the engine already in macOS and weighs 2.9 MB.",
            ],
            better: [],
            fixed: []
        ),
    ]
}

/// Every version's notes, newest first: Settings › About › What's New…
struct ReleaseNotesPanel: View {
    let close: () -> Void

    var body: some View {
        Plate(AppLocalization.text("What's New"), width: 560, close: close) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(ReleaseNotes.all, id: \.version) { note in
                        version(note)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .listHeight(480)
        }
    }

    private func version(_ note: ReleaseNotes.Note) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Search \(note.version)")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                if !note.date.isEmpty {
                    Text(AppLocalization.text(note.date))
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.faint)
                }
            }
            Text(AppLocalization.text(note.headline))
                .font(.system(size: 13))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            list("New", note.new)
            list("Better", note.better)
            list("Fixed", note.fixed)
        }
    }

    @ViewBuilder
    private func list(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(AppLocalization.text(title))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Palette.faint)
                        Text(AppLocalization.text(line))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12.5))
                }
            }
        }
    }
}
