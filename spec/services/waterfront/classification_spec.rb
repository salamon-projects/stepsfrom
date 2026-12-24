require "rails_helper"

RSpec.describe Waterfront::Classification do
  let(:destination) { create(:destination) }
  let(:property) { create(:property, destination:) }

  # Returns the stored waterfront result.
  def classify(record = property)
    described_class.new(record.reload).call.reload.waterfront
  end

  it "classifies a property 20 m from the sea across a beach as direct" do
    create(:water_feature, geom: east_west_line(north_m: 20))
    create(:beach, geom: box(south_m: 5, north_m: 20))

    result = classify
    expect(result).to have_attributes(category: "direct", water_kind: "sea", crosses_road: false)
    expect(result.distance_m).to be_within(1).of(20)
    expect(result.water_point.last).to be > property.lonlat.y
    expect(result.measured_at).to be_present
  end

  it "downgrades to near when a road lies between" do
    create(:water_feature, geom: east_west_line(north_m: 40))
    create(:road_segment, geom: east_west_line(north_m: 20))

    expect(classify).to have_attributes(category: "near", crosses_road: true)
  end

  it "ignores a road behind the property" do
    create(:water_feature, geom: east_west_line(north_m: 40))
    create(:beach, geom: box(south_m: 5, north_m: 40))
    create(:road_segment, geom: east_west_line(north_m: -20))

    expect(classify).to have_attributes(category: "direct", crosses_road: false)
  end

  it "notes a promenade without downgrading" do
    create(:water_feature, geom: east_west_line(north_m: 40))
    create(:beach, geom: box(south_m: 25, north_m: 40))
    create(:road_segment, category: "promenade", highway: "footway", geom: east_west_line(north_m: 20))

    expect(classify).to have_attributes(category: "direct", crosses_promenade: true)
  end

  it "treats a property on a wide sandy beach as direct" do
    create(:water_feature, geom: east_west_line(north_m: 120))
    create(:beach, geom: box(south_m: 10, north_m: 120))

    result = classify
    expect(result).to have_attributes(category: "direct", beach_surface: "sand")
    expect(result.distance_to_beach_m).to be_within(1).of(10)
  end

  it "is seafront, not beachfront, on a harbour quay with the nearest beach further along the coast" do
    create(:water_feature, geom: east_west_line(north_m: 15))
    create(:beach, surface: "pebble", geom: box(south_m: 0, north_m: 15, west_m: 225, east_m: 320))

    result = classify
    expect(result).to have_attributes(category: "seafront", beach_surface: "pebble", beach_at_water_m: nil)
    expect(result.distance_to_beach_m).to be_within(1).of(225)
    expect(Property.published).to include(property)
  end

  it "is seafront when a beach next to the property does not reach the water where it is measured" do
    create(:water_feature, geom: east_west_line(north_m: 30))
    # Sand beside the house that stops well short of the water (a lawn or
    # terrace beach behind a quay).
    create(:beach, geom: box(south_m: -10, north_m: 0, west_m: 20, east_m: 300))

    result = classify
    expect(result.category).to eq("seafront")
    expect(result.beach_at_water_m).to be_within(1).of(36)
  end

  it "classifies 250 m as walkable" do
    create(:water_feature, geom: east_west_line(north_m: 250))

    expect(classify.category).to eq("walkable")
  end

  it "excludes a property 700 m away even when a booking site calls it beachfront" do
    create(:water_feature, geom: east_west_line(north_m: 700))
    create(:listing, property:, claims_beachfront: true)

    expect(classify.category).to eq("not_waterfront")
    expect(Property.published).not_to include(property)
    expect(Property.beachfront_claim_conflicts).to include(property)
  end

  it "is unknown until water has been imported for the destination" do
    expect(classify.category).to eq("unknown")
  end

  it "updates the existing result instead of adding another" do
    create(:water_feature, geom: east_west_line(north_m: 20))
    classify
    classify

    expect(Verification.where(property:).count).to eq(1)
  end

  it "keeps updated_at when re-measuring finds nothing new, so lastmod stays honest" do
    create(:water_feature, geom: east_west_line(north_m: 20))
    first = classify
    travel 1.week

    second = classify
    expect(second.measured_at).to be > first.measured_at
    expect(second.updated_at).to eq(first.updated_at)
    expect(property.reload.updated_at).to be < 1.day.ago

    create(:road_segment, geom: east_west_line(north_m: 10))
    expect(classify).to have_attributes(category: "near", updated_at: be_within(1.second).of(Time.current))
  end

  it "measures from the building closest to the water when there are several" do
    create(:water_feature, geom: east_west_line(north_m: 60))
    near = box(south_m: -30, north_m: 30, west_m: -20, east_m: 20)
    far = box(south_m: -300, north_m: -200, west_m: -50, east_m: 50)
    rings = [ far, near ].map { |polygon| polygon.exterior_ring.points.map { |p| [ p.x, p.y ] } }
    one = create(:property, destination:, footprint: near)
    several = create(:property, destination:, footprint: Geo.multi_polygon(rings))

    expect(classify(several).distance_m).to eq(classify(one).distance_m).and be_within(1).of(30)
  end

  it "measures from the footprint edge rather than the centre" do
    create(:water_feature, geom: east_west_line(north_m: 60))
    create(:beach, geom: box(south_m: 35, north_m: 60))
    with_footprint = create(:property, destination:, footprint: box(south_m: -30, north_m: 30, west_m: -20, east_m: 20))

    result = classify(with_footprint)
    expect(result.distance_m).to be_within(1).of(30)
    expect(result.category).to eq("direct")
  end

  it "records how far a booking site's position is from ours" do
    create(:water_feature, geom: east_west_line(north_m: 20))
    lon, lat = offset(north_m: 300)
    create(:listing, property:, reported_latitude: lat, reported_longitude: lon)

    classify
    expect(property.reload.coord_mismatch_m).to be_within(1).of(300)
    expect(property).to be_coordinate_mismatch
  end
end
