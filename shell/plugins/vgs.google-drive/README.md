# Google Drive

VGS syncs folders on this computer with Google Drive. VGS copies newer files both ways. Two-way sync also repeats moves, renames and deletions on the other side. It runs every hour while you are logged in, also while VGS is closed.

![The Google Drive page in Settings](../../../docs/images/plugins/vgs.google-drive-page.webp)

## Features

- Folder pairs: each pair joins one Google Drive folder and one folder on this computer.
- Sync every hour while you are logged in, and at once with Sync now.
- Set Two-way sync in Settings. VGS keeps saved choices. Fresh installs start with it on. After an update, existing pairs stay with it off when no choice was saved.
- With Two-way sync on, a file of yours that you delete here goes to the trash of Google Drive. When a file is deleted on Google Drive, VGS keeps your copy in Kept copies for 30 days.
- A file that another account owns cannot go to your trash. When you remove it here, it leaves the shared folder and stays in its owner's Google Drive. If Google does not allow that either, VGS puts the file back on this computer. VGS tells you once for each sync.
- Google can let you view a file but not change it. If you change such a file here, VGS puts Google's version back and keeps yours in Kept copies for 30 days.
- VGS skips Google Drive shortcuts. A copy already on this computer stays here outside sync, even if you rename or remove the shortcut. Move it out of the synced folder to keep it separately.
- If two-way sync already includes a shortcut copy, set up that pair again. Setup lists the copies it leaves out. To include a path again after the shortcut is gone, review the folders and repeat setup.
- With Two-way sync on, ordinary-file moves and renames reach the other side. Between pairs, VGS copies the file to its destination and removes the old copy after both pairs run; this is not one physical rename.
- Google Docs, Sheets, Slides and Drawings stay on Google Drive. With Two-way sync on, their Word, Excel, PowerPoint and SVG copies are in a separate folder, offered from the flyout. Changes to these copies do not go back. Edit and rename Google documents on Google Drive.
- When both sides changed, the newer file wins. VGS keeps a losing local version in Kept copies for 30 days; a losing Google Drive version goes to its trash, or stays in the file's version history when another account owns the file. If neither version is newer, both changed files stay for you to choose. A removal made while the other side edits a file can preserve the edit.
- Google decides how long it keeps the trash and old versions. Once the trash is empty, its files are gone. For ordinary overwrites, Google may remove a revision after 30 days or 100 newer versions. To retain it, select Keep forever in [Manage versions](https://support.google.com/drive/answer/2409045).
- With Two-way sync off, newer files copy both ways, and deleted files come back at the next sync. Changing the switch itself changes no files and keeps pauses.
- Editor temporary files, unfinished downloads, Git folders, keys and credential files are never copied.
- A bar icon and its flyout show the sync state and the files that need you, with the fix one click away where VGS can run it.
- A notification when Google Drive needs you: a sign-in, a failed sync or a file that needs you.
- Pause stays on after a restart.

## Setup

Open the Google Drive page in Settings. Needs attention, at the top of the Settings tab, lists the steps that are left. A step that is done leaves the list.

1. At the top, Open the step-by-step guide opens [Get your Google Drive keys](#get-your-google-drive-keys). Follow it to make your Client ID and Client secret in Google Cloud.
2. Under Google account, select Add key beside Client ID and beside Client secret, and paste each key into its masked field. The Client ID ends in `.apps.googleusercontent.com`. The Client secret starts with `GOCSPX-`. VGS stores every key in your keyring.
3. Beside Google account, select Sign in. Google opens in your browser. Step 6 of the guide says what to select on each Google screen.
4. Beside First folder pair, select Add a folder pair and choose a name, the Google Drive folder and the folder on this computer. A folder pair cannot be your home folder, a folder that holds a Git repository, a folder of VGS or your system services, or the whole Drive, and two pairs cannot overlap. A folder that another person shares with you is only a shortcut in your Drive, and VGS cannot sync a shortcut. The hourly schedule turns on with the first folder pair.
5. If Two-way sync is on, a pair that needs setup stays stopped. The notice names the affected folders. Select Set up two-way sync from the notice or flyout to open that pair's setup, or choose a pair when several need it. The same action beside Two-way sync setup, under Needs attention, always asks you to choose a pair. Keep other writers paused. Review earlier removals and moves, make the ordinary files match in both folders, then review the roots and preview. Confirm only when the preview shows the changes you want; No is selected first. Setup keeps the pair's pause. A failed or canceled setup must be reviewed and confirmed again.
6. When a tool is missing, select Install beside it: under Needs attention for a tool that Google Drive needs, or under Extras for an optional one.

The setup preview lists the folders to create where only one side has them, missing access files to create in both folders and unchanged Google document download copies to move into the separate download folder. A file on one side only stops setup, which names it. VGS keeps their subfolders. It moves only copies that match their saved sync record, and never replaces an existing download or discards a file. Edited or unknown copies and duplicate names on Drive stop setup with paths and instructions. Declining the preview creates no folders or access files and moves no copies.

After a sync with Two-way sync off, or a change to the account, folders or sync rules, two-way sync waits for this review and setup again. An unused off/on toggle can reuse a completed setup. A pair that an earlier version stopped because Google refused a removal starts again by itself.

Two-way sync stops if the next step would delete more than half the files in either folder. Some files may already have changed. Check both folders and undo unintended deletions or renames before retrying.

For intended removals, open Google Drive from the bar. The flyout offers Allow once only for an unpaused pair when VGS can verify every removal and at least one synced file will remain on each side. It shows file and folder counts for each affected side and can show up to four folder names and four file paths per side.

Pause other writers and keep both folders unchanged on every computer until sync finishes. Select Allow once. The terminal lists every file by side and folder. If the list opens in `less`, press q after reviewing it to reach the question.

Check the removal counts for each side. No is selected first. Confirm only if every removal is right. VGS checks the full list again before syncing. The higher limit applies only to the first pass. The usual limit applies to any repeat and every later sync.

Google document copies in the separate download folder can keep old names after a Drive-side rename or removal. With Two-way sync off, VGS downloads these copies into the synced folder; the setup preview handles them before two-way sync starts.

The Settings tab lists your folder pairs. Remove, in a pair's More actions menu, stops its sync after you confirm. Sign out, beside Google account on the same tab, stops the sync and removes the sign-in from your keyring. Either way, your files stay on this computer and in Google Drive. Disabling the plugin does not stop the hourly sync.

## Get your Google Drive keys

Google Drive needs a Client ID and a Client secret from your own Google account. Use the Google account whose Drive you sync in every step.

1. **[Make a project](https://console.cloud.google.com/projectcreate).** Name it VGS and select Create.
2. **[Turn on the Google Drive API](https://console.cloud.google.com/flows/enableapi?apiid=drive.googleapis.com).** Choose the VGS project if Google asks for one, then select Enable.
3. **[Describe your app to Google](https://console.cloud.google.com/auth/overview).** Google Auth Platform opens. Select Get started. Name the app VGS and give your email. For Audience, choose Internal if your account belongs to a Google Workspace organization, else External. Accept the Google API Services User Data Policy and select Create.
4. **[Publish the app](https://console.cloud.google.com/auth/audience).** Do this step only for External. On Audience, select Publish app. A new app starts in Testing. Google ends each sign-in to an app in Testing 7 days after you allow access, and Google Drive then stops until you sign in again ([Google](https://support.google.com/cloud/answer/15549945)).
5. **[Make the client](https://console.cloud.google.com/auth/clients).** On Clients, select Create client. For Application type, choose Desktop app, then select Create. Copy the Client ID and the Client secret now. Google shows the secret only when it makes the client ([Google](https://developers.googleblog.com/en/usability-and-safety-updates-to-google-auth-platform/)).
6. **Paste and sign in.** Add each key under Google account on the Settings tab, then select Sign in. On "Google hasn't verified this app", select Advanced, then Go to VGS. It is your own app. Tick the box for Google Drive access and select Continue.

If you lost the Client secret, open your client on [Clients](https://console.cloud.google.com/auth/clients) and select Add secret ([Google](https://support.google.com/cloud/answer/15549257)). Copy the new secret, then replace the Client secret under Google account on the Settings tab.

[developer.md](developer.md) states the sync contract, the conflict records, the credential rules, the files and the runner's commands.
