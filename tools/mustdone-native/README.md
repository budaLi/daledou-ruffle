# Native “Today's Tasks” replacement

The original `mustdone` module is incompatible with the current Ruffle text
layout path. Private builds that bundle a compatible main SWF should replace
`MustDoneControllor` with the source in this folder.

With FFDec:

```text
ffdec-cli -importScript input.swf output.swf tools/mustdone-native
```

The patched controller calls the host callback `mustdone`. The Android bridge
maps that callback to the native `daily_task` WebView panel, which requests
`cmd=dailytask` directly and does not load the external `mustdone` SWF.
