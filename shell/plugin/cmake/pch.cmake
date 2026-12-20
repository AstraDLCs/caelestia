# Load-bearing, not a pure optimisation: some headers rely on these being present
# (iutils.hpp uses QQmlEngine without including it), so turning the PCH off does
# not currently compile. Keep the list to third-party headers — a project header
# here would rebuild every target whenever that header changed.
add_library(caelestia-pch INTERFACE)
target_precompile_headers(caelestia-pch INTERFACE
    <qobject.h>
    <qqmlintegration.h>
    <qstring.h>
    <qqmlengine.h>
    <qloggingcategory.h>
    <qvariant.h>
    <qtimer.h>
    <qdir.h>
    <qlist.h>
    <qstringlist.h>
    <qpointer.h>
)
