# Third-party notices

## NDI®

Vista sends its picture using NDI®. **NDI® is a registered trademark of Vizrt NDI AB.** Learn more at <https://ndi.video/>.

Vista.app includes the NDI® runtime library (`Contents/Frameworks/libndi.dylib`), unmodified and with its publisher's
signature, as distributed in the NDI® SDK for Apple. The build server downloads it from the publisher at build time;
it is not part of this repository's source code. The library's own licence notices are included in the app as
`Contents/Resources/libndi_licenses.txt`. Use of the NDI® runtime is subject to the NDI® SDK licence agreement
published by Vizrt NDI AB.

Vista is not affiliated with, sponsored or endorsed by Vizrt NDI AB.

### Terms for the NDI® components

These terms apply to the NDI® runtime library bundled in Vista.app (and only to it; Vista's own code is under the
repository's licence):

- You may not modify, reverse engineer, decompile or disassemble the NDI® SDK or the NDI® libraries, except to the
  extent applicable law expressly permits it despite this restriction.
- The NDI® components are provided "as is". Vizrt NDI AB and its licensors disclaim all warranties, express or implied,
  including merchantability, fitness for a particular purpose and non-infringement, and are not liable for any damages
  arising from their use.
- You must comply with all applicable export and import laws and regulations when using or redistributing the NDI®
  components.
- NDI® SDK and runtime: Copyright © Vizrt NDI AB. All rights reserved. NDI® is a registered trademark of Vizrt NDI AB.
- The full NDI® SDK licence agreement: <http://ndi.link/ndisdk_license>. The library's own third-party notices are
  in `Vista.app/Contents/Resources/libndi_licenses.txt`.
- The NDI® runtime is kept current: Vista's builds fetch the latest NDI® SDK for Apple from its publisher at least monthly.

## ProPresenter

ProPresenter is a product of Renewed Vision. Vista works alongside it as an NDI® video source and can listen to its
audio output; it is not affiliated with Renewed Vision.

## Everything else

Vista's scenes are drawn procedurally by its own shaders: no third-party images, models or textures are used.
Vista uses only Apple's system frameworks (SwiftUI, AppKit, Metal, Core Audio, CoreMIDI, Network).
