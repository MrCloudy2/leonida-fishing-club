# Dock trial dependencies

[Club](../../../NOTICE.md) supplies the MIT trial, catalogue and original controller.
The private build links the unmodified core, auxiliary, base, string, table and math
sources of [Lua 5.4.7](https://www.lua.org/ftp/lua-5.4.7.tar.gz) by Lua.org, PUC-Rio
(MIT) directly into DockTrial.asi. The full Lua notice in notices/NOTICE.md applies
to this plugin too. No extra Lua installation or runtime script loader is required.

The [ViceHook SDK](https://github.com/0x000NULL/vicehook/tree/01ab1838b89446963f27db5faad2a047b6cb1138/sdk/inc)
by Ethan Aldrich (MIT) provides main.h, types.h, nativecaller.h and natives.h.
The plugin uses a subset of the generated ScriptHook VI NativeDB wrappers
(CC BY 4.0, unchanged). Keep the packaged ViceHook LICENSE, NOTICE.md,
LICENSE-nativedb, MinHook.txt and Club-LICENSE. V01 supplies the modified hook
and official menu. See [V01](../../../research/vicehook.md) for changes.
