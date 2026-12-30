# Third-party notices

## NDI®

Vista sends its picture using NDI®. **NDI® is a registered trademark of Vizrt NDI AB.** Learn more at <https://ndi.video/>.

Vista.app includes the NDI® runtime library (`Contents/Frameworks/libndi.dylib`), unmodified and with its publisher's
signature, as distributed in the NDI® SDK for Apple. The build server downloads it from the publisher at build time;
it is not part of this repository's source code. The library's own licence notices are included in the app as
`Contents/Resources/libndi_licenses.txt`. Use of the NDI® runtime is subject to the NDI® SDK licence agreement
published by Vizrt NDI AB.

Vista is not affiliated with, sponsored or endorsed by Vizrt NDI AB.

## ProPresenter

ProPresenter is a product of Renewed Vision. Vista works alongside it as an NDI® video source and can listen to its
audio output; it is not affiliated with Renewed Vision.

## Everything else

Vista's scenes are drawn procedurally by its own shaders: no third-party images, models or textures are used.
Vista uses only Apple's system frameworks (SwiftUI, AppKit, Metal, Core Audio, CoreMIDI, Network).
