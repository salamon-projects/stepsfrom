# Whether the click's link was marked by outbound_links.js. Null for clicks
# logged before the mark existed.
class AddMarkedToOutboundClicks < ActiveRecord::Migration[8.1]
  def change
    add_column :outbound_clicks, :marked, :boolean
  end
end
