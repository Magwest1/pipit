# Manual acceptance

Automated core tests and complete bundle compilation do not establish interactive behavior. Before the first release, check:

- First launch, both default hotkeys, recording replacements, collisions, and restoration after an unavailable replacement.
- The 500-point panel opens at the top right of the current display’s usable area. Materials follow light/dark appearance and Reduce Transparency, with no pink gradient or icon controls.
- Text in every card supports click-to-place-caret, drag-to-select, ⌘C, undo, and direct inline editing. Autosaves preserve selection; switching notes cannot reuse the previous note’s undo contents.
- ⌘Enter saves the focused draft, leaves it in the stack, and focuses a fresh draft. Return and Shift–Enter stay as line breaks. ⌘Enter on a saved card preserves any unfinished top draft.
- Hiding, Escape, clicking outside, and swiping the top draft right preserve its text in edit. Swiping the top draft left reveals the same Copy / Archive tray on its right edge; even a long left swipe must never save, archive, or hide the draft. Relaunch restores the unfinished draft instead of silently turning it into a saved card.
- Scroll vertically through the gap below the draft, between saved cards, and near the fading stack edge. These transparent areas must remain part of the app instead of sending input to the desktop or another window.
- Verify horizontal direction with Natural Scrolling both enabled and disabled. Keep the pointer still while a moving card edge passes beneath it: the starting card must retain the whole gesture and the cursor must not switch into text selection. A new gesture must still work on another card afterward.
- Saved cards swipe right into the restore archive; a short or cancelled gesture does not archive them. Left swipe reveals a 20%-width tray with horizontal Copy and Archive buttons. Trackpad momentum must not cause duplicate actions or vertical scrolling to archive a note.
- Mouse dragging on the card’s edge swipes it; text dragging selects normally. A gesture already committed to archive still completes if the panel hides immediately afterward.
- Two saved cards remain visible before the stack fades; all older notes are reachable by normal scrolling. Option-scroll inside a long note accesses its remaining text.
- Copy updates the clipboard and closes the action tray. Archive shifts the original notes left while keeping the overlay’s right edge anchored, and opens a full-height scrollable stack on the right. Archive text is selectable; Restore returns the card to saved notes without changing the draft. Close or Escape closes the archive before dismissing notes. Restore Notes in the menu bar remains usable after the last saved card is archived. Keep/Unpin is available from the edge’s context menu.
- The existing seven-day inactivity and recovery rules remain; opening or selecting a note does not renew its expiry. Unfinished drafts, pinned notes, and actively edited notes remain protected, including after a restart and while another card is being edited.
- While the app is open, change or remove a note file outside Pipit. Saving must show a readable error and preserve the external change and in-memory text. Copy unsaved text before restarting. Corrupt `notes.json`, duplicate note IDs, or corrupt `draft.json` must be reported without replacing the original files.
- Move storage with saved notes, archived notes, and an unfinished draft. Verify restart uses the new folder. Existing destination files must remain intact; a failed move must keep the source and remove partial destination copies.
- Start recording a shortcut, then click another control. The original title must return, and subsequent typing must not change the shortcut. The same physical shortcut must be rejected even if its label differs.
- Screen permission grant/denial, Escape cancellation, repeated capture, Retina and non-Retina displays, monitors arranged above/left, and unplugged displays. Drag outside the display in both directions; the capture must stay within its bounds. Repeat the capture shortcut while the screenshot is being prepared; it must not start another operation. Cancel during screenshot preparation and inference; temporary capture folders must be removed.
- Notes and capture over another app's full-screen Space; restore typing focus after dismissal.
- Model install, cancellation, retry after interrupted download, offline OCR, helper crash, timeout, and memory pressure.
- Screenshots of Norwegian, code, small UI text, tables, empty regions, and long text. Record cold/warm latency and peak memory; check hallucinations and truncation.
- Clipboard changes during inference stay intact; last result remains available from the menu.
- Developer ID dry run, notarization, stapling, and installation on a clean macOS 14+ machine.
