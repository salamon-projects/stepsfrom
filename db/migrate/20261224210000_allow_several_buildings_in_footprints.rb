# A property drawn as several buildings (an OSM multipolygon relation with more
# than one outer ring) keeps them all, as a MultiPolygon. The column takes any
# geometry instead of only MultiPolygon, so existing rows stay Polygons and the
# previous version of the app can read them while a deploy switches over.
class AllowSeveralBuildingsInFootprints < ActiveRecord::Migration[8.1]
  def up
    execute "ALTER TABLE properties ALTER COLUMN footprint TYPE geography(Geometry, 4326)"
  end

  # Goes back to the largest building of each property.
  def down
    execute <<~SQL
      UPDATE properties SET footprint = (
        SELECT part.geom::geography FROM ST_Dump(footprint::geometry) part ORDER BY ST_Area(part.geom) DESC LIMIT 1
      ) WHERE GeometryType(footprint::geometry) = 'MULTIPOLYGON'
    SQL
    execute "ALTER TABLE properties ALTER COLUMN footprint TYPE geography(Polygon, 4326)"
  end
end
