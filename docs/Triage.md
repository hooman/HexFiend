# Triage

When this rewrite began, the [original project](https://github.com/HexFiend/HexFiend) had 80 open issues and pull
requests. This is what became of each.

**Done** means that the app or the library does it. **Gone with the old code** means that the cause does not exist any
more. **Not planned** comes with a reason, which may change.

## Pull Requests

| | Request | | |
|---|---|---|---|
| [552](https://github.com/HexFiend/HexFiend/pull/552) | Mach‑O template: skip empty strings, raise the limit | Done | Applied to the template |
| [548](https://github.com/HexFiend/HexFiend/pull/548) | JPEG template: files from iPhones | Done | Applied |
| [547](https://github.com/HexFiend/HexFiend/pull/547) | Swift 6 error in `hexf` | Gone with the old code | `hexf` is new and builds in Swift 6 mode |
| [546](https://github.com/HexFiend/HexFiend/pull/546) | Theme colours | Gone with the old code | Colours come from the system and from four schemes; there are no theme files to parse |
| [544](https://github.com/HexFiend/HexFiend/pull/544) | Number of columns in the View menu | Done | *View → Bytes per Line*, with the same choices |
| [540](https://github.com/HexFiend/HexFiend/pull/540) | ID3v2 template | Done | Applied |
| [539](https://github.com/HexFiend/HexFiend/pull/539) | Android binary XML template | Done | Applied |
| [538](https://github.com/HexFiend/HexFiend/pull/538) | Wherigo GWC template | Done | Applied |
| [536](https://github.com/HexFiend/HexFiend/pull/536) | Lines drawn over the status bar | Gone with the old code | The view clips |
| [532](https://github.com/HexFiend/HexFiend/pull/532) | Data inspector layout | Gone with the old code | The inspector is SwiftUI and sizes itself |
| [521](https://github.com/HexFiend/HexFiend/pull/521) | Pad `uint -hex` with zeros | Done | Same behaviour, with a test |
| [515](https://github.com/HexFiend/HexFiend/pull/515) | Better text about `_bits` | Done | Part of the new [reference](../Sources/HexFiendTemplates/HexFiendTemplates.docc/Articles/TemplateReference.md) |
| [513](https://github.com/HexFiend/HexFiend/pull/513) | Scrolling inside a larger scroll view | Done | `HexView.isScrollable = false` |
| [506](https://github.com/HexFiend/HexFiend/pull/506) | Swift package instead of framework | Done | The package is the project now |

## Issues

| | Request | | |
|---|---|---|---|
| [551](https://github.com/HexFiend/HexFiend/issues/551) | “Jump to Offset” shows “Move Selection” | Done | One command, *Go to Offset*, and one choice: go or select |
| [550](https://github.com/HexFiend/HexFiend/issues/550) | Is this dead? | – | This fork is an answer |
| [549](https://github.com/HexFiend/HexFiend/issues/549) | Last version for each macOS | Done | In the README: 3.0 needs macOS 26, and the original project has the older ones |
| [545](https://github.com/HexFiend/HexFiend/issues/545) | More colour presets | Done | *View → Color Bytes*: by kind, spectrum, temperature |
| [543](https://github.com/HexFiend/HexFiend/issues/543) | `hexf` does not build | Gone with the old code | See 547 |
| [542](https://github.com/HexFiend/HexFiend/issues/542) | Resize the template panel | Done | Drag the edge of the inspector |
| [535](https://github.com/HexFiend/HexFiend/issues/535) | “Highlight Selection” only marks the first range | Gone with the old code | Bookmarks replace highlights |
| [534](https://github.com/HexFiend/HexFiend/issues/534) | “Remove All Highlights” does not redraw | Gone with the old code | The view observes the bookmarks |
| [533](https://github.com/HexFiend/HexFiend/issues/533) | “Show in Template” picks the wrong entry | Done | The list follows the caret to the smallest entry that contains it |
| [531](https://github.com/HexFiend/HexFiend/issues/531) | Export template results as text | Done | *Copy All as Text*, `hexf template`, and a Shortcuts action |
| [530](https://github.com/HexFiend/HexFiend/issues/530) | Select empty sections | Done | Every entry has a position |
| [528](https://github.com/HexFiend/HexFiend/issues/528) | Broken cursor in the find field | Gone with the old code | The field is a system text field |
| [527](https://github.com/HexFiend/HexFiend/issues/527) | Detect the encoding | Done | UTF‑8 and UTF‑16, when a file opens |
| [526](https://github.com/HexFiend/HexFiend/issues/526) | “Line number” means byte number | Done | It is called *offset* everywhere |
| [525](https://github.com/HexFiend/HexFiend/issues/525) | Find takes the focus from its field | Done | Return goes on and on |
| [524](https://github.com/HexFiend/HexFiend/issues/524) | Regular expressions | Done | Over bytes, in linear time |
| [523](https://github.com/HexFiend/HexFiend/issues/523) | The progress bar is wrong | Done | It measures what has been searched |
| [522](https://github.com/HexFiend/HexFiend/issues/522) | Finding is slow in large files | Done | Several cores, large blocks |
| [517](https://github.com/HexFiend/HexFiend/issues/517) | Wildcards in `.types`, file name in templates | Done | Both, with `filename` and `fileextension` |
| [516](https://github.com/HexFiend/HexFiend/issues/516) | Windows shrink after comparing | Gone with the old code | Windows remember their size |
| [512](https://github.com/HexFiend/HexFiend/issues/512) | Shift JIS is decoded wrongly | Done | Characters of several bytes are decoded as such |
| [511](https://github.com/HexFiend/HexFiend/issues/511) | Limit the length of a file | Not planned | Rare, and *Overwrite* covers the usual case. We would reconsider for a concrete use |
| [510](https://github.com/HexFiend/HexFiend/issues/510) | Find misses things | Done | Tests compare the search with a simple one on random data |
| [509](https://github.com/HexFiend/HexFiend/issues/509) | Copyright years | Done | Fixed, and the app is much smaller again |
| [503](https://github.com/HexFiend/HexFiend/issues/503) | iOS | Not planned | The engine has no AppKit in it, so someone could write the view |
| [500](https://github.com/HexFiend/HexFiend/issues/500) | Swift Package Manager | Done | See 506 |
| [488](https://github.com/HexFiend/HexFiend/issues/488) | Display errors in very large files | Done | Tested up to 2⁵⁰ bytes |
| [487](https://github.com/HexFiend/HexFiend/issues/487) | A picture of the contents | Done | In part: the map. No grids of pixels |
| [485](https://github.com/HexFiend/HexFiend/issues/485) | Show the caret | Done | A system caret for inserting, a frame for overwriting |
| [484](https://github.com/HexFiend/HexFiend/issues/484) | Decode more than once | Done | *New from Selection → Decode…*, as often as you like |
| [480](https://github.com/HexFiend/HexFiend/issues/480) | How deep are the sections? | Done | `sectiondepth` |
| [472](https://github.com/HexFiend/HexFiend/issues/472) | Replace distributed notifications | Done | `hexfiend:` links |
| [471](https://github.com/HexFiend/HexFiend/issues/471) | XPC for the helper | Gone with the old code | There is no helper |
| [470](https://github.com/HexFiend/HexFiend/issues/470) | SMAppService for the helper | Gone with the old code | There is no helper |
| [467](https://github.com/HexFiend/HexFiend/issues/467) | Colours from templates | Done | `color` |
| [462](https://github.com/HexFiend/HexFiend/issues/462) | Settings shrink the compare window | Gone with the old code | They do not change windows |
| [459](https://github.com/HexFiend/HexFiend/issues/459) | Settings with a toolbar | Done |  |
| [451](https://github.com/HexFiend/HexFiend/issues/451) | Sparkle 2 | Not planned | Updates come from GitHub releases. No dependencies |
| [447](https://github.com/HexFiend/HexFiend/issues/447) | First and last match | Done | In *Edit → Find* |
| [437](https://github.com/HexFiend/HexFiend/issues/437) | Choose templates by `requires` | Done | Together with the type |
| [436](https://github.com/HexFiend/HexFiend/issues/436) | Evaluate sections when they are opened | Not planned | A script has one position and one set of variables, and later parts depend on earlier ones. Templates run in the background instead |
| [430](https://github.com/HexFiend/HexFiend/issues/430) | Templates in the background | Done | With a button to stop |
| [427](https://github.com/HexFiend/HexFiend/issues/427) | Tcl will be gone from macOS | Done | We have [our own](decisions/0005-templates.md) |
| [417](https://github.com/HexFiend/HexFiend/issues/417) | Names for bookmarks | Done | And colours |
| [404](https://github.com/HexFiend/HexFiend/issues/404) | Bytes per line | Done | See 544 |
| [383](https://github.com/HexFiend/HexFiend/issues/383) | `pos` after changing the anchor | Done | Positions count from there |
| [380](https://github.com/HexFiend/HexFiend/issues/380) | Wildcards | Done | `DE ?? B?` |
| [376](https://github.com/HexFiend/HexFiend/issues/376) | Faster search without case | Done | The same speed as with it |
| [366](https://github.com/HexFiend/HexFiend/issues/366) | Keep highlights | Done | Bookmarks are [kept](decisions/0008-bookmarks.md) |
| [359](https://github.com/HexFiend/HexFiend/issues/359) | Options for both sides of a comparison | Done | Both sides always look the same |
| [338](https://github.com/HexFiend/HexFiend/issues/338) | Go from difference to difference | Done | ⌘] and ⌘[ |
| [337](https://github.com/HexFiend/HexFiend/issues/337) | Results with what is around them | Done | The panel with search results |
| [335](https://github.com/HexFiend/HexFiend/issues/335) | Search only in a selection | Done | A range, though not a column |
| [306](https://github.com/HexFiend/HexFiend/issues/306) | Colour what was edited | Done | Red until you save |
| [283](https://github.com/HexFiend/HexFiend/issues/283) | Compare parts at different offsets | Done | Select a part in both windows, then compare |
| [273](https://github.com/HexFiend/HexFiend/issues/273) | Template on a selection | Done | *Start at Selection* |
| [260](https://github.com/HexFiend/HexFiend/issues/260) | Find field scrambles UTF‑16 | Gone with the old code | See 528 |
| [259](https://github.com/HexFiend/HexFiend/issues/259) | New file from a range | Done | *New from Selection* |
| [258](https://github.com/HexFiend/HexFiend/issues/258) | Elastic scrolling | Done | It is the system's own scroll view |
| [238](https://github.com/HexFiend/HexFiend/issues/238) | Bits | Done | A column that shows them, and a row in the inspector to change them |
| [236](https://github.com/HexFiend/HexFiend/issues/236) | Number of results | Done | In the find bar |
| [194](https://github.com/HexFiend/HexFiend/issues/194) | Fill | Done | *Edit → Fill Selection* |
| [185](https://github.com/HexFiend/HexFiend/issues/185) | UTF‑8 in the text column | Done | See 512 |
| [168](https://github.com/HexFiend/HexFiend/issues/168) | Keys in the template list | Done | Return and Space select the bytes, ⌘C copies the value |
| [119](https://github.com/HexFiend/HexFiend/issues/119) | Another first offset | Done | *View → Offsets → Start Counting At* |
| [78](https://github.com/HexFiend/HexFiend/issues/78) | Replace All takes all memory | Done | One pass, and short gaps are copied rather than linked |
