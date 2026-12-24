module Osm
  # One element of an Overpass `out geom` response. timestamp and version
  # come only with `out geom meta` (who edited it is never kept).
  Element = Data.define(:type, :id, :tags, :lat, :lon, :coords, :members, :timestamp, :version) do
    def self.from_json(json)
      new(
        type: json.fetch("type"),
        id: json.fetch("id"),
        tags: json.fetch("tags", {}),
        lat: json["lat"],
        lon: json["lon"],
        coords: coords_from(json["geometry"]),
        members: Array(json["members"]).map { |m| { role: m["role"], coords: coords_from(m["geometry"]) } },
        timestamp: json["timestamp"].presence && Time.iso8601(json["timestamp"]),
        version: json["version"]
      )
    end

    def self.coords_from(geometry)
      Array(geometry).compact.map { |p| [ p.fetch("lon"), p.fetch("lat") ] }
    end

    def node? = type == "node"
    def way? = type == "way"
    def relation? = type == "relation"

    def closed?
      coords.size >= 4 && coords.first == coords.last
    end

    # Ring for area features: a closed way, or the largest outer ring of a
    # multipolygon relation.
    def area_coords
      return coords if way? && closed?

      outer_rings.max_by { |ring| ring_area(ring) }
    end

    def line
      Geo.line(coords) if way? && coords.size >= 2
    end

    def polygon
      ring = area_coords
      Geo.polygon(ring) if ring
    end

    # Every building of the element: a Polygon, or a MultiPolygon when a
    # relation has several outer rings (a hotel spread over a few buildings).
    def footprint
      rings = relation? ? outer_rings : []
      rings.size > 1 ? Geo.multi_polygon(rings) : polygon
    end

    # Representative point: the node itself, or the mean of the ring's
    # vertices (good enough for building-sized areas).
    def point
      return Geo.point(lon:, lat:) if node? && lat && lon

      vertices = area_coords || coords
      vertices = vertices[0...-1] if vertices.size > 1 && vertices.first == vertices.last
      return if vertices.empty?

      Geo.point(lon: vertices.sum(&:first) / vertices.size, lat: vertices.sum(&:last) / vertices.size)
    end

    private

    # The closed rings the outer members form. A ring is often split over
    # several ways (a beach shares one side with the coastline), listed in any
    # order and direction: join them end to end. Pieces that never close are
    # left out.
    def outer_rings
      pieces = members.filter_map { |m| m[:coords] if m[:role] == "outer" && m[:coords].size >= 2 }
      rings = []
      while (ring = pieces.shift)
        until ring.first == ring.last
          index = pieces.index { |piece| [ piece.first, piece.last ].include?(ring.last) } or break
          piece = pieces.delete_at(index)
          piece = piece.reverse unless piece.first == ring.last
          ring += piece.drop(1)
        end
        rings << ring if ring.size >= 4 && ring.first == ring.last
      end
      rings
    end

    # Shoelace area in square degrees; only used to compare rings of one element.
    def ring_area(ring)
      lon0, lat0 = ring.first
      ring.each_cons(2).sum { |(x1, y1), (x2, y2)| (x1 - lon0) * (y2 - lat0) - (x2 - lon0) * (y1 - lat0) }.abs / 2
    end
  end
end
