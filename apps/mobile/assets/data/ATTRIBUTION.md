# World country geometry attribution

`world_countries.geojson` is a property-reduced copy of Natural Earth
`ne_110m_admin_0_countries`, downloaded from the Natural Earth Vector GitHub
repository on 2026-09-12:

https://github.com/nvkelso/natural-earth-vector/tree/master/geojson

Natural Earth data is in the public domain. No permission is needed to use the
data. Natural Earth asks for, but does not require, credit. The app displays
`Natural Earth (Public Domain)` adjacent to the map.

License and terms: https://www.naturalearthdata.com/about/terms-of-use/

Only properties were removed and `ISO_A2_EH` was preferred as the ISO-2 join
key when available. Polygon and MultiPolygon coordinates were not generated or
replaced. Features without a usable ISO-2 code remain in the geometry as
unselectable land rather than being silently fabricated or assigned to a
country.
