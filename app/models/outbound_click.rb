# One visitor click-out to a booking site. No IP address or user identifier is
# stored. marked says whether the page's scripts had run (outbound_links.js);
# it is nil for clicks from before that was recorded.
class OutboundClick < ApplicationRecord
  belongs_to :listing, optional: true
  belongs_to :property, optional: true

  validates :provider, presence: true
end
