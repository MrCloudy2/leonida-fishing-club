-- N03 · Supplier site catalogue. Every site ships disabled and unmeasured. A site activates
-- only after a private measured override (see README) enables it. No coordinates here.
-- Sources are public claims about the area, not measurements; see the visit checklist.
-- N04: every regular supplier sells fish, passes and cooler upgrades on the one Club ledger.
-- Only Key Lento talks (Dot). Registry and counter still honour a site with fewer services.
return {
    {id="key_lento", name="Key Lento landing", services={shop=true, sell=true, pass=true, upgrade=true, talk=true},
        radius=4.0, vertical=2.5, enabled=false,
        source="Existing E02h/QUEST02 supplier; position comes from the host (vh.club_supplier) or an override"},
    {id="lake_leonida", name="Lake Leonida jetty", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=2.5, enabled=false,
        source="Freshwater spot (Salt Fish, Candy Fish): leonidatoolkit.com/guides/fishing, gtavl.com/news/gta-6-fishing"},
    {id="port_gellhorn", name="Port Gellhorn pier", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=2.5, enabled=false,
        source="Gulf coast, Atlantic Tarpon near Draper Island Bridge: leonidatoolkit.com/guides/fishing"},
    {id="vice_beach", name="Vice Beach pier", services={shop=true, sell=true, pass=true, upgrade=true},
        radius=4.0, vertical=3.0, enabled=false,
        source="Atlantic, Cobia and Thread Herring off Vice Beach: leonidatoolkit.com/guides/fishing, meowdb.com/gta6/wildlife/fishing"},
}
