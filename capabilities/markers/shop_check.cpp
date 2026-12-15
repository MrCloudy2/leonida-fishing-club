// Build check only: the M02 binding compiles against the pinned SDK. Not a plugin.
#include "vicehook.h"
template class m02::ShopMarker<m02::ViceHookMarkers>;
