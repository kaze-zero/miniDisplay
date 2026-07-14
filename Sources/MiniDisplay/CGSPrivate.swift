import CoreGraphics

// Private CoreGraphics/SkyLight symbol, re-exported by CoreGraphics.
// Confirmed present on this machine via:
//   dyld_info -exports .../CoreGraphics -> [re-export] _CGSConfigureDisplayEnabled (_SLSConfigureDisplayEnabled from SkyLight)
// Toggling `enabled` to false powers off the built-in panel and removes it
// from the desktop arrangement (clamshell-equivalent) without closing the lid.
@_silgen_name("CGSConfigureDisplayEnabled")
func CGSConfigureDisplayEnabled(_ config: CGDisplayConfigRef,
                                _ display: CGDirectDisplayID,
                                _ enabled: Bool) -> CGError
