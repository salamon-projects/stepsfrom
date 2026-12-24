require "rails_helper"

RSpec.describe PropertiesHelper do
  describe "#property_map_data" do
    let(:property) { create(:property, :direct) }

    # Leaflet reads this as several polygons, each a list of rings.
    it "draws one building" do
      property.update!(footprint: Geo.polygon([ [ 2.0, 41.0 ], [ 2.1, 41.0 ], [ 2.1, 41.1 ] ]))

      expect(helper.property_map_data(property.reload)[:footprint])
        .to eq([ [ [ [ 41.0, 2.0 ], [ 41.0, 2.1 ], [ 41.1, 2.1 ], [ 41.0, 2.0 ] ] ] ])
    end

    it "draws every building and starts the measurement at the one nearest the water" do
      far = [ [ 2.0, 41.0 ], [ 2.1, 41.0 ], [ 2.1, 41.1 ] ]
      near = [ [ 3.0, 41.0 ], [ 3.1, 41.0 ], [ 3.1, 41.1 ] ]
      property.update!(footprint: Geo.multi_polygon([ far, near ]))
      property.waterfront.update!(water_point: [ 3.2, 41.1 ])

      data = helper.property_map_data(property.reload)
      expect(data[:footprint].size).to eq(2)
      expect(data[:measurement][:from]).to eq([ 41.1, 3.1 ])
    end
  end
end
