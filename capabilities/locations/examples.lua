-- SYNTHETIC EXAMPLE COORDINATES. Not places in the game. Offline tests and walkthroughs only.
-- They activate only in a registry built with allow_synthetic=true.
local S = {}
S.SITES = {
    {id="key_lento", name="Key Lento landing", services={shop=true, sell=true, pass=true, upgrade=true, talk=true},
        radius=4.0, vertical=2.5, enabled=true, synthetic=true, position={x=100.0, y=-50.0, z=2.0}},
    {id="lake_leonida", name="Lake Leonida jetty", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=2.5, enabled=true, synthetic=true, position={x=900.0, y=1200.0, z=31.0}},
    -- Overlaps lake_leonida on purpose: 5 m apart, both 4 m radius.
    {id="port_gellhorn", name="Port Gellhorn pier", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=2.5, enabled=true, synthetic=true, position={x=905.0, y=1200.0, z=31.0}},
    -- Disabled: must never activate or get a marker.
    {id="vice_beach", name="Vice Beach pier", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=3.0, enabled=false, synthetic=true, position={x=-300.0, y=400.0, z=5.0}},
}
return S
