require "rails_helper"

RSpec.describe Osm::Element do
  def relation(*members)
    described_class.from_json(
      "type" => "relation", "id" => 1,
      "members" => members.map do |role, coords|
        { "type" => "way", "role" => role, "geometry" => coords.map { |lon, lat| { "lon" => lon, "lat" => lat } } }
      end
    )
  end

  def ring_points(element)
    element.polygon.exterior_ring.points.map { |point| [ point.x.round(6), point.y.round(6) ] }
  end

  let(:corners) { [ [ 2.0, 41.0 ], [ 2.1, 41.0 ], [ 2.1, 41.1 ], [ 2.0, 41.1 ] ] }

  it "joins outer ways listed in any order and direction into one ring" do
    a, b, c, d = corners
    element = relation([ "outer", [ a, b ] ], [ "outer", [ a, d ] ], [ "outer", [ b, c ] ], [ "outer", [ d, c ] ])

    expect(ring_points(element)).to eq([ a, b, c, d, a ])
  end

  it "takes the largest of several outer rings and ignores inner ones" do
    small = [ [ 3.0, 41.0 ], [ 3.01, 41.0 ], [ 3.01, 41.01 ], [ 3.0, 41.0 ] ]
    a, b, c, d = corners
    element = relation([ "outer", small ], [ "inner", [ a, b, c, d, a ] ], [ "outer", [ a, b, c ] ], [ "outer", [ c, d, a ] ])

    expect(ring_points(element)).to eq([ a, b, c, d, a ])
  end

  it "keeps every building of a relation in its footprint, and a single one as a polygon" do
    a, b, c, d = corners
    other = [ [ 3.0, 41.0 ], [ 3.01, 41.0 ], [ 3.01, 41.01 ], [ 3.0, 41.0 ] ]
    single = relation([ "outer", [ a, b, c ] ], [ "outer", [ c, d, a ] ])
    several = relation([ "outer", other ], [ "outer", [ a, b, c ] ], [ "outer", [ c, d, a ] ])

    expect(single.footprint).to eq(single.polygon)
    expect(several.footprint.geometry_type).to eq(RGeo::Feature::MultiPolygon)
    expect(several.footprint.num_geometries).to eq(2)
  end

  it "has no polygon when the outer ways do not close" do
    a, b, c, d = corners

    expect(relation([ "outer", [ a, b ] ], [ "outer", [ b, c ] ], [ "outer", [ c, d ] ]).polygon).to be_nil
    expect(relation([ "outer", [ a, b ] ], [ "outer", [ c, d ] ]).polygon).to be_nil
  end

  it "keeps a closed way as it is" do
    a, b, c, = corners
    geometry = [ a, b, c, a ].map { |lon, lat| { "lon" => lon, "lat" => lat } }
    element = described_class.from_json("type" => "way", "id" => 2, "geometry" => geometry)

    expect(ring_points(element)).to eq([ a, b, c, a ])
  end
end
