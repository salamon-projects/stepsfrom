# StepsFrom

Finding and comparing **true** beachfront holidays.

Booking sites label many stays "beachfront" that are across a road or a long walk
from the water. [StepsFrom](https://stepsfrom.com) lists only properties whose position we have
**measured** against OpenStreetMap data, listed automatically once the measurement
puts them on the waterfront. For each one it shows
the distance to the water, what lies in between, and links to the booking sites that
carry it, with the cheapest one first once prices are available.

Principles:

- **No scraping.** Property and map data come from OpenStreetMap (ODbL). Booking-site
  links and prices come only from official affiliate programmes and APIs.
- **The measurement decides.** A booking site's "beachfront" label is stored as a
  hint and used to flag conflicts. It is never used to list a property.

## Stack

Ruby 4.0, Rails 8.1, PostgreSQL 16 + PostGIS 3 (`activerecord-postgis-adapter`),
HAML, SCSS (`dartsass-rails`), Propshaft. Pages are rendered on the server, with no
Hotwire, Stimulus or importmap. The only JavaScript is `app/assets/javascripts/map.js`,
which draws the maps with Leaflet 1.9.4 (vendored in `vendor/assets/leaflet`, BSD-2).
Background jobs and cache run on Solid Queue and Solid Cache. Tests use RSpec.

## Setup

You need PostgreSQL with the PostGIS extension, e.g. `apt install postgresql-16-postgis-3`.

```bash
bundle install
bin/rails db:setup      # creates the databases, loads the schema and seeds
bin/dev                 # Rails server + Sass watcher on http://localhost:3000
```

In development the seeds also load **Demo Bay**, a fictional bay with sample
properties and made-up prices, so you can try the site without importing any data.
The admin is at `/admin`; in development and test it accepts `admin` / `admin`.

The database connection reads `DB_HOST`, `DB_PORT`, `DB_USER` and `DB_PASSWORD`, or a
`DATABASE_URL` with the `postgis://` scheme.

## Workflow

1. **Destination.** Six launch destinations are seeded: Makarska Riviera, Poreč,
   Hvar, Kassandra, Chania coast and Rhodes east coast. They start unpublished. Add
   or adjust destinations in the admin by bounding box. A destination can instead
   have an area of another shape (see [Destination areas](#destination-areas)).
2. **Import.** Fetch coastline, lakes, beaches, roads and accommodation from
   the Overpass API, then measure every property. Run it with "Import from OSM" in
   the admin, or with:
   ```bash
   bin/rails osm:import[makarska-riviera]
   bin/rails osm:import_all
   ```
   Busy Overpass servers are retried with backoff across several public
   instances; `OVERPASS_URLS` (comma-separated) replaces the list. In production a weekly
   refresh is scheduled (`config/recurring.yml`). The admin's Destinations page shows
   each import's current step, or how it ended (counts or the error), and refreshes
   itself while one runs; "Imports" lists the history.

   Running an import again updates what is there. Map features (coastline,
   lakes, beaches, roads) that OSM no longer returns inside the bounding box are
   removed, so measurements always use the current map (features within about
   100 m of the box's edge are kept, and a layer that comes back empty removes
   nothing). Properties are never deleted: one that OSM no longer returns is
   flagged, leaves the site and is listed under "Not in OSM" in the admin. Until an
   admin edits or hides a property, its name, position and details follow OSM.

   The import also keeps each property's OSM tags (`osm_tags`), last edit and
   version (`out geom meta`; who edited it is not kept), without touching
   `updated_at`. Two things keep an imported property off the site until an admin
   looks (admin view "Needs review"): a tag saying it is mainly something else
   (`non_lodging_tag`, e.g. `amenity=dive_centre`, any `shop`, or a name with
   "Diving"/"Dive Center"/"Scuba"; a hotel's
   restaurant or bar does not count), approved with "It is a place to stay"; and
   the same name within 60 m of another property, ignoring words such as "Hotel"
   or "Apartments" (`duplicate_of_id`: the one with a building outline, else the
   older, is kept, and the repeat's page redirects to it), undone with "They are
   different places". A Greek name without an English or international form in
   OSM is transliterated (ELOT 743, `Transliteration`); the original is kept in
   `local_name` and shown under the title.

   Every Monday the websites of listed properties are checked
   (`Websites::Checker`, or `bin/rails websites:check` by hand). A page that is
   empty, missing (404/410), on a parked or vanished domain, or failing twice in a
   row loses its "Official website" link; sites that refuse automated checks keep
   it. The admin lists them under "Broken website"; entering a new address there
   checks it afresh. Whether a property still operates is a different question,
   left for when booking-site APIs can confirm it is bookable.
3. **Check.** Properties measured in a listed category (beachfront, right on the
   water without a beach, steps from the water, short walk) are on the site
   automatically; nobody approves them. In the
   admin, "On the site" lists them. Correct a position if needed (which measures the
   property again), or hide one that is closed, misplaced or not a real
   accommodation. Edited and hidden properties keep their name, position and details
   on later imports.
   "OTA claim conflicts" lists properties that a booking site calls beachfront but
   that we measured further away.
4. **Listings.** Once `STAY22_AID` is set, every property gets automatic listings
   (see [Automatic listings](#automatic-listings)). For the properties that matter
   most, add or correct the property's own page on Booking.com, Expedia,
   Hotels.com, Vrbo, Agoda or Trip.com: "Booking links" in the admin is the queue
   of each stay's page on Booking.com, Expedia and Agoda (see
   [below](#each-stays-own-page-on-bookingcom-expedia-and-agoda)). Optionally enter the position the site
   shows. If it is more than 150 m from ours, the property is flagged.
5. **Publish** the destination.

To re-measure without re-importing:

```bash
bin/rails waterfront:classify[makarska-riviera]
```

## How properties are classified

`Waterfront::Measurer` (`app/services/waterfront/measurer.rb`) measures in PostGIS,
from the building outline when OSM has one (the closest building when a stay is
drawn as several), otherwise from the point:

- the geodesic distance to the nearest sea coastline or lake (rivers are left out: a riverbank is not a beach);
- whether the straight line to the water crosses a road or railway (tunnels excluded)
  or a promenade/path, and whether it runs over a mapped beach;
- the nearest beach and its surface (sand, pebble or rock), and whether a beach
  right next to the property reaches the water where it was measured;
- how far the positions reported by booking sites are from ours.

`Waterfront::Classifier` turns this into a category, using the thresholds in
`config/waterfront.yml`:

| Category | Rule (defaults) |
|---|---|
| Verified beachfront (`direct`) | No road or railway in between, and water ≤ 50 m; or ≤ 150 m across a beach that starts within 20 m. And a beach at the door: the line to the water crosses a mapped beach, or a beach within 30 m of the property reaches the water within 30 m of the measured point |
| Right on the water, no beach (`seafront`) | As close as beachfront with no road in between, but no beach at the door: a harbour quay, pier or rocks |
| Steps from the water (`near`) | Water ≤ 100 m |
| Short walk to the water (`walkable`) | Water ≤ 300 m |
| `not_waterfront` | Further: never listed |
| `unknown` | No water imported for the destination yet |

The public "How we verify and rank" page shows the same thresholds. It is required
for ranking transparency, so keep it accurate when you change them.

### Verified attributes

Waterfront is the first of several **verified attributes**. Each result is a
row in `verifications` (single-table inheritance): `Verifications::Waterfront`
holds the category, the headline distance (`distance_m`), the measurement
details in `evidence`. Properties keep only location data, plus `hidden_at`
and `reviewed_at` for an admin's decisions. A property is listed once its
waterfront result is in a listed category and it lies inside its destination's
area, unless it is hidden, missing from OSM or of an excluded kind (below).

### Destination areas

A destination's area (`destinations.area`) is normally the rectangle of the
bounding box entered in the admin. Where no rectangle fits the coast, the area is
a polygon from `config/destination_areas.yml`, keyed by slug:

- **Kassandra**: its box also covers the west coast of Sithonia (Nikiti, Porto
  Carras, Elia, Vourvourou), and Cape Kanistro, Kassandra's south-east tip, lies
  further east than Sithonia's west coast, so the area is the peninsula only.
- **Brač**: its box also covers the mainland Omiš Riviera (Ruskamen, Mimice,
  Nemira, Duće, Pisak), which once made up more than half of Brač's listed
  stays, so the area is the island only (the box's north edge drops from 43.42
  to 43.405 N with it).

Seeds use the polygons on a fresh install; an existing database gets each from a
migration (`20261128120000_give_kassandra_its_peninsula_area`,
`20261128140000_give_brac_its_island_area`); changing the file alone changes
nothing.

- **Listing.** `Property.published` requires the property to lie inside its
  destination's area (`Property.in_destination_area`, compared in plain lon/lat
  like the Overpass boxes). Properties outside it stay in the database and in
  admin, which says "outside the destination's area"; their public pages are not
  found, and they leave every count, guide and the sitemap.
- **Import.** Overpass is still queried by the bounding box (the area's
  envelope), and map features are removed by that box. A new property is only
  added when it lies inside the area; a property assigned earlier keeps its
  destination and is updated from OSM, but is not listed while outside the area.
- **Admin.** The four bounding box numbers show the polygon's envelope. Saving
  the destination without changing them keeps the polygon. **Changing any of
  them replaces the area with that rectangle** (the edit form warns about it), and
  for Kassandra that lists Sithonia's properties under Kassandra again (for Brač,
  the mainland's under Brač). To change a
  polygon, edit the file and add a migration that sets it.

### Excluded kinds

`config/listing.yml` lists property kinds kept off the public site
(`excluded_kinds`, values of `Property::KINDS`; default: `camp_site`). They are
left out of `Property.published`, so out of every destination, country and home
page count, search and its kind filter, guide and `sitemap.xml`, and their
property pages redirect (301) to the destination page. They are still imported
from OSM (`tourism=camp_site`, which also covers many caravan sites), measured
and shown in admin as "kind not shown"; nothing is deleted. To show them again,
empty the list (`excluded_kinds: []`) and restart (in production, deploy): no
re-import is needed. The "How we verify" page names the excluded kinds.

To add an attribute, for example a verified sea view:

1. Create `app/models/verifications/sea_view.rb` (`< Verification`) with its
   `CATEGORIES`, `LISTED_CATEGORIES` and `store_accessor :evidence` keys.
   `subject` distinguishes several results of one type, for example one per
   landmark for a landmark view.
2. Write the measuring service (like `Waterfront::Classification`) that saves it.
3. Add the badge texts under `config/locales/en.yml` and show the result in the
   admin "Verifications" block and on the public pages.

## Guides

Guide pages (`/guides/:slug`, `Guide`, `GuidesController`) are written for a
search phrase, such as "Hvar beachfront hotels", and rank one destination's
published stays: verified beachfront first, then by measured distance, 15 by
default. The copy lives in `config/guides.yml`, one entry per guide keyed by its
slug: the destination slug, title, meta description, H1, link text, intro
paragraphs and FAQ. Placeholders such as `%{direct}`, `%{closest}` or
`%{direct_max_m}` are filled from the database and `config/waterfront.yml`, so
the figures stay true after re-measuring (the file lists them all). An optional
`kinds` list (values of `Property::KINDS`) restricts the guide to those kinds,
both the ranked list and every figure in the copy; the current guides leave out
campsites and hostels and say so in their copy (campsites are also off the whole
site, see Excluded kinds). Crikvenica Riviera, Benidorm, Barcelona, Lloret de Mar
& Tossa, Villasimius and Marbella have no guide on purpose: they had too few
verified beachfront stays to rank (the file's header lists the counts). An optional `exclude` list of property slugs leaves
those properties out of the guide's list and figures in the same way, for a
published property that is not what the guide is about (a dive centre mapped as
a hotel, say); it stays on the destination page, so hide it in the admin to take
it off the site. To add a
guide, add an entry and restart (in production, deploy). A guide whose
destination does not exist, is unpublished or lists nothing of its kinds is not found, and
it is not linked from the destination and country pages or listed in
`sitemap.xml`. Keep the copy in line with the "How we verify" page: the
distance is a straight line to the shoreline, not a walking route.

A guide page has the same dates and guests form as destination and property
pages (`shared/_stay_fields`, a plain GET back to the guide). With a valid stay
its booking buttons pass the dates, guests and children's ages to `/go/:listing_id`
and prices are fetched and shown as on destination pages, but the ranking stays
by measured distance. A guide with stay parameters is `noindex` and has no
canonical link, like destination and property pages; the sitemap and JSON-LD do
not change.

## Affiliate links

Pages show the buttons only once the visitor has given valid dates; until then the
offers name the booking sites and prompt for dates, and "Check prices" opens the
calendar at the missing date (`data-needs-dates`, `stay_fields.js`). Bots collect and follow every
`/go` link but do not fill in dates, so a `/go` request without a valid stay is sent
back to the property page and not logged.

Buttons go through `/go/:listing_id`. That route logs the click (provider, dates and
source page, no IP address) and redirects to the booking site with the visitor's
dates filled in (`config/affiliates.yml`). Once a programme approves the site, set
its tracking template. The template must contain `{url}`, which is replaced by the
URL-encoded target:

| Variable | Example |
|---|---|
| `BOOKING_TRACKING_URL` | CJ deep link: `https://www.anrdoezrs.net/click-<PID>-<AID>?url={url}` |
| `EXPEDIA_TRACKING_URL`, `HOTELS_COM_TRACKING_URL`, `VRBO_TRACKING_URL` | Expedia Group Travel Creator link format |
| `AGODA_TRACKING_URL`, `TRIP_COM_TRACKING_URL` | as provided by the programme |

Until a template is set, that site's buttons link directly (untracked), and the
admin shows a warning.

### Automatic listings

Looking up 3,000+ properties on each booking site by hand doesn't scale, so
`Affiliate::AutoListings` gives every property a listing on each site that has a
way to find it (`stay22` / `search_url` in `config/affiliates.yml`):

- With `STAY22_AID` (an id from the [Stay22 hub](https://hub.stay22.com)), a
  [Stay22 Allez](https://dev.stay22.com/docs/allez) link for Booking.com, Expedia
  and Agoda. Stay22 finds the property by name and position and forwards the
  visitor with our affiliate id; the visitor's dates and guests are passed on.
- Once Booking.com's own programme is set up (`BOOKING_TRACKING_URL`), Booking.com
  links search the site for the property's name instead.

Stay22 matches names approximately and a search shows a list, so automatic
listings often land on a search of the area instead of the property (11 of 24 in
a November 2026 check reached the right hotel). Automatic listings are
refreshed after every OSM import and daily (`config/recurring.yml`); run
`bin/rails affiliate:auto_listings[slug]` (or the Deploy workflow's
`auto-listings` command) to do it now. "Switch off" hides an automatic listing
for good. Listings an admin entered are never touched. Without `STAY22_AID` or
a tracking URL nothing is created, and removing them removes the automatic
listings again.

### Each stay's own page on Booking.com, Expedia and Agoda

Every listing on those three sites has an `ota_status` (`Listing::OTA_STATUSES`):

| status | the button | `/go/:id` |
|---|---|---|
| `unreviewed` (new listings) | "Search on Booking.com", a search by name and position, with a note saying so | Stay22 Allez search, as before |
| `uncertain` (a candidate page waits for an admin) | same as unreviewed | same |
| `matched` (`canonical_url`, `ota_hotel_id`) | "Check prices" | Stay22 Allez with `link=` the property's page (`Affiliate::Stay22.direct_url`; `ALLEZ_DIRECT_PARAMS` can add `hid`), or the site's own tracking around the page once its programme is set up |
| `missing` | not shown | 302 to the property page, no click logged |

The heading names or counts only the buttons shown ("Check prices on
Booking.com", "Compare prices on Booking.com and Agoda", "Compare prices on 3
booking sites"; "Look it up on …" while none is matched). When every site is
missing, the panel offers one search of the area instead ("Search stays near
{name} on Booking.com", `/go/:id/nearby`). `config.x.ota_hide_unreviewed`
(`config/application.rb`, per site, all false) can leave unreviewed and
uncertain buttons out too, once a site's queue is worked down. Listings an
admin entered are `matched`.

**Audit import.** `db/data/ota_link_audit.csv` is an offline audit of every
listed property on the three sites (Agoda by its public search and property
coordinates, Expedia from Common Crawl copies and web searches, Booking.com by
web search; see the CSV's `method` and `evidence`). `bin/rails
ota_links:import[path]` (`OtaLinks::AuditImport`) loads it, keyed by `go_id`
(the listing id) with the slug as fallback: `matched` with confidence ≥ 0.80
becomes matched, `missing` ≥ 0.55 missing, `blocked`/`pending` unreviewed, the
rest uncertain with the row's page or first candidate. A match made for
another name or a point > 30 m away becomes uncertain. Every other automatic
listing follows the file, so an updated audit upgrades what an earlier import
wrote (uncertain to matched, a refreshed page or confidence, uncertain to
missing); a listing already matched that the file now calls uncertain stays
matched if the row points at the same page. It never overwrites a listing an
admin set (`match_source = "admin"`: confirmed, pasted, marked missing) or
entered, and running it again changes nothing. Each deploy that changes the
CSV runs it once as a job from a migration
(`20261202130000_import_ota_link_audit`, `20261207120000_reimport_ota_link_audit`
for the 2026-12-07 audit); do the same for the next update, or re-run it by
hand.

**Admin queue.** "Booking links" shows one row per stay with a cell per site:
status, confidence, the name and distance found, and the candidate or matched
page, which opens on the site itself (not through `/go` or Stay22, so no click
is counted). Confirm, paste the right page (`OtaLinks::UrlParser` keeps only
`booking.com/hotel/{cc}/{slug}.html`, Expedia's `h{id}` and Agoda's property
id, and refuses searches and city pages), mark missing (only after searching
the site for it), or reset to unreviewed. Guide stays come first in guide
order, then the most clicked; filters by site, status, destination,
confidence; strong candidates first among uncertain ones. Counters at the top.

**Invalidation.** A match holds for the name and point it was made for
(`name_snapshot`, `lat_snapshot`, `lng_snapshot`). When a property is renamed or
moves more than 30 m (`OtaLinks::Invalidation`), matched becomes uncertain
(the page kept as the candidate) and missing becomes unreviewed.

**Status and backfill.** `bin/rails ota_links:status` prints per-site counts
(all, listed, in guides) and exits 1 while any listing is unreviewed.
`bin/rails ota_links:backfill[ota]` (`OtaLinks::Backfill`,
`OtaLinkBackfillJob`) walks unreviewed listings in queue order through a
site's `OtaLinks::Resolver`; a failed lookup leaves the listing unreviewed with
`last_error` (never missing) and the run stops after 9 failures in a row.
**No resolvers exist yet** (TODO): new listings stay unreviewed (a search, as
before) until an admin works them or a resolver is added. Before automating
Agoda lookups, check with Agoda/Stay22 that they are allowed (or use Agoda's
partner content feed); never mark Booking.com missing from its sitemaps alone;
Expedia blocks servers. The Stay22 Direct Travel API must not be used to store
hotel ids.

In production these variables come from the repository's Actions **variables**
(not secrets: they appear in links anyway): `STAY22_AID` and the
`*_TRACKING_URL` templates. Set one, then deploy (Actions → Deploy → `deploy`)
and run `auto-listings`.

### Stay22 map with live prices

With `STAY22_AID` set, property and destination pages show a "Show map with live
prices" button under the map (`shared/_stay22_map`). Stay22's map is third-party
content that may set cookies, and the site promises cookieless first-party
measurement, so nothing loads from stay22.com until the visitor clicks: the page
holds the address in a `data-stay22-map` attribute and `stay22_map.js` adds the
iframe on click (without JavaScript the button stays hidden).
`Affiliate::Stay22.map_url` builds `https://www.stay22.com/embed/gm` with the
documented [parameters](https://dev.stay22.com/docs/maps/parameters) only: `aid`,
`lat`, `lng`, `zoom` (15 for a property, 12 for a destination), `campaign` (the
destination slug, word characters only) and, with a valid stay, `checkin`,
`checkout`, `adults` and `children`. The CSP allows frames from
`https://www.stay22.com` and nowhere else. The privacy page says the map loads
only after a click; keep it accurate if this changes.

### Things to do (activity sites)

Destination and guide pages can end with a small "Things to do" block linking to
a search for the destination on GetYourGuide and/or Viator. It is a convenience,
not a ranking: we don't pick, check or order the activities. Each button goes
through `/go/activities/<provider>/<destination slug>` (`OutboundController#activities`),
which logs an `OutboundClick` (provider `getyourguide` or `viator`, no listing or
property, the page clicked on) and redirects. The sites, their parameters and
optional per-destination search terms (e.g. `zakynthos-south` → "Zakynthos") are
in `config/activities.yml`; `Affiliate::Activities` builds the links.

A site is shown only when all of its ids are set; with none set the block (and
its mention on the affiliate disclosure page) is not rendered at all, and the
redirect returns 404:

| Site | Variables | Link we build |
|---|---|---|
| GetYourGuide | `GETYOURGUIDE_PARTNER_ID` | `https://www.getyourguide.com/s/?q=<search term>&partner_id=<GETYOURGUIDE_PARTNER_ID>` |
| Viator | `VIATOR_PID` **and** `VIATOR_MCID` (one alone shows nothing) | `https://www.viator.com/searchResults/all?text=<search term>&pid=<VIATOR_PID>&mcid=<VIATOR_MCID>&medium=link&campaign=<destination slug>` |

- **GetYourGuide**: sign up in the [Partner Portal](https://partner.getyourguide.com/)
  as a publisher/content creator ("I post on my website"). Appending
  `partner_id` to any GetYourGuide URL attributes the visit (31-day cookie), see
  [Deep links 101](https://partner.getyourguide.support/hc/en-us/articles/13981115676061-Deep-links-101).
- **Viator**: sign up at [partners.viator.com](https://partners.viator.com/signup?program=affiliate)
  ([partner resources](https://partnerresources.viator.com/)). Any live viator.com
  URL may be linked, but `pid`, `mcid` and `medium` must be passed unaltered or
  payouts and reporting break; `campaign` (letters, numbers, dashes) is optional
  and we set it to the destination slug, see
  [Create links](https://partnerresources.viator.com/travel-content/links/create-links/).

Like the other affiliate ids these are repository Actions **variables**, passed
through `config/deploy.yml`; set them and deploy.

## Prices

Prices come from **providers** (`app/services/prices/provider.rb`). Each one wraps
an official API: a booking site's partner API or a licensed aggregator. Quotes are
cached in `price_quotes` for the provider's TTL (6 hours by default, 55 minutes for Stay22). When dates are
given, destination pages sort by the cheapest fresh quote.

The one real provider is **Stay22** (`Prices::Providers::Stay22`, the
[Direct Travel API](https://dev.stay22.com/docs/api)). It switches on when the
repository secret `STAY22_API_KEY` is set (a key from the Stay22 hub, which Stay22
must approve for the API) and the app is deployed. It asks for the prices of a
destination's whole area (one property's surroundings on a property page), matches
each result to a property by position (within 40 m, or 250 m with a shared name
word) and gives each of the property's listings the price of the same booking site.
Stay22 allows keeping prices for an hour at most, so quotes expire after 55 minutes
and the hourly purge deletes them. Prices are fetched by `RefreshPricesJob`; a page
asked for new dates says so and reloads once after five seconds (`?priced=1`).

Other providers depend on partner approval (for example Agoda Partners, the
Booking.com Demand API or Expedia Rapid). To add one, subclass `Prices::Provider`
in `app/services/prices/providers/` and list it in `PRICE_PROVIDERS`
(comma-separated; without it, `stay22` is used when its key is set). Development
uses the `fake` provider, which returns made-up prices and refuses to run in
production.

## Search engines and AI assistants

AI assistants mostly answer from search indexes (ChatGPT search and Copilot from
Bing, Gemini from Google), so being indexed and quotable is what makes them find
and cite the site. Nothing here addresses them in hidden text; the content is
the same for people and crawlers.

- **IndexNow.** `IndexnowJob` (daily, `config/recurring.yml`) submits the pages
  whose content changed since its last successful run to
  [IndexNow](https://www.indexnow.org) (Bing, Yandex, Seznam, Naver…): every
  sitemap page on the first run, then changed listed stays with their
  destination, country, guide and home pages (`IndexnowUrls`, the same
  `updated_at` rule as the sitemap's `lastmod`). The key is derived from
  `secret_key_base` (`Indexnow.key`) and served at `/indexnow-key.txt`; nothing
  to configure. Only production submits; `INDEXNOW=0` (add it to
  `config/deploy.yml`'s `env.clear`) turns it off. The last run's time is kept
  in Rails.cache: if it is lost, the next run submits everything again.
- **`/llms.txt`** ([llmstxt.org](https://llmstxt.org)): a plain-text summary of
  the method and thresholds and a link to every destination with its current
  figures, guide and country hub (`pages/llms.text.erb`).
- **Quotable figures.** Each destination's masthead states, in sentences, how
  many stays are listed, how many are verified beachfront (with the
  thresholds) and in the other categories, and the date of the last
  successful OSM import (`DestinationsHelper#destination_facts`,
  `Destination#last_measured_at`). Guides already carry their figures and
  an FAQ (with `FAQPage` JSON-LD).
- AI crawlers are allowed in `robots.txt` like any other; they are only left
  out of the analytics (`config/analytics.yml`).

## Analytics

Page views are counted on our own server, without cookies, local storage,
scripts or any outside service (`PageView`, `PageViewTracking` in
`ApplicationController`). Each successful HTML `GET` of a public page adds one
`page_views` row: the time, the path without its query string, the referring
site's host (none when the visitor came from this site), `utm_source`,
`utm_medium` and `utm_campaign` (cut to 100 characters), a coarse device class
(mobile/desktop), a country only when a `CF-IPCountry` header is present (it is
not today: the site is not behind a CDN, and no GeoIP lookup is done), and
`visitor_hash`: a truncated SHA-256 of the IP address and user agent with a salt
derived from `secret_key_base` and the UTC date. The salt is never stored and
changes every day, so a visitor cannot be followed from one day to the next. The
IP address and user agent themselves are not stored.

Not counted: other methods and statuses, non-HTML responses, `/admin`, `/go`
(click-outs are logged in `outbound_clicks`), `/up`, `sitemap.xml`,
`robots.txt`, prefetches, the automatic reload that shows fresh prices
(`?priced=1`), requests sending `DNT: 1` or `Sec-GPC: 1`, and user agents that
are empty or match the bot list in `config/analytics.yml` (search engines, SEO
tools, link previews, AI crawlers, monitors, HTTP libraries, headless
browsers; add a word there to exclude another), and scripts that borrow a
browser's user agent but not its headers (no `Accept-Language`, or Chrome, Edge
or Firefox without `Sec-Fetch-Mode`; only whether the headers are present is
checked). Recording is a single
`INSERT`; if it fails the error is logged and the page is served anyway.

Page views are deleted after 180 days by a daily job (`PurgePageViewsJob`,
`config/recurring.yml`). `PAGE_VIEW_RETENTION_DAYS` (a repository *variable*)
or `retention_days` in `config/analytics.yml` changes the period; the privacy
page states it.

**Reading the dashboard** (admin → Analytics, `/admin/analytics`): pick the last
24 hours, 7, 30 or 90 days (days and hours are UTC). The four headline figures
are compared with the period of the same length just before (a percentage, or
percentage points for the rate; "No data" when that period has none, e.g.
beyond the retention period). "At a glance" names the busiest day (hour),
the most viewed page, the main kind of referring site and the site most
click-outs went to. The charts (`AnalyticsHelper`, inline SVG; tooltips from
`analytics_charts.js`, the browser's own without JavaScript) show page views
and click-outs per day, or per hour for the last 24 hours, with the figures
also in a table under the page view chart.

- *Visitors* counts distinct visitor hashes. Because the hash
  changes daily, someone who comes back on three days counts three times, and
  two people sharing an IP address and browser on the same day count once.
- *Click-out rate* divides all logged click-outs (booking and activity
  sites) by page views. A click-out is logged only when it was made on one of
  our pages (the browser sends it as the referrer) and passes the same bot
  check as page views; crawlers and link checkers opening `/go` links directly
  are redirected but not counted.
- *People or bots?* splits click-outs by `outbound_clicks.marked`:
  `outbound_links.js` adds `marked=1` to the `/go` links once a page's scripts
  run, which programs that only read the HTML never do. It is measured only:
  marked and unmarked clicks are redirected and counted the same way (null =
  clicks from before 25 December 2026).
- *Top referrers* shows only hosts; many apps and private browsing send none,
  so direct visits are undercounted there. *Where visits from other sites come
  from* groups the same hosts into search engines, AI assistants, social media
  and other sites by the `referrer_kinds` lists in `config/analytics.yml` (add
  a domain there to classify another site).
- *Things to do* lists clicks on the activity sites (`/go/activities/...`),
  which record no listing, by site and by the page clicked on, with that page's
  destination.
- *Guide click-through* gives each guide's page views, the click-outs whose
  source page is the guide, and their ratio.

## Deploying (Kamal, Hetzner)

Production runs on one server with [Kamal](https://kamal-deploy.org): the app
container behind kamal-proxy (Let's Encrypt TLS for `stepsfrom.com` and
`www.stepsfrom.com`, www redirects to the bare domain) and a PostGIS container
(`stepsfrom-db`). See `config/deploy.yml`.

Deploys run from GitHub Actions (`.github/workflows/deploy.yml`): every push to
`main` deploys automatically once CI passes on it. A red CI never deploys, and
pull requests only run CI. The image is built on the runner and pushed to
`ghcr.io/salamon-projects/stepsfrom` with the workflow's own `GITHUB_TOKEN`.
When a Kamal update needs a newer kamal-proxy than the server runs, the deploy
replaces the proxy first (a few seconds of downtime).

One-time server preparation (Ubuntu 24.04, as the `deploy` user):

```bash
curl -fsSL https://get.docker.com | sudo sh
sudo usermod -aG docker deploy
```

Repository secrets (Settings → Secrets and variables → Actions):

| Secret | Value |
|---|---|
| `SSH_PRIVATE_KEY` | Private key whose public half is in `~deploy/.ssh/authorized_keys` |
| `SECRET_KEY_BASE` | `openssl rand -hex 64` |
| `POSTGRES_PASSWORD` | `openssl rand -hex 24` |
| `ADMIN_USER`, `ADMIN_PASSWORD` | Admin login |

Then, from Actions → Deploy → Run workflow:

1. `setup`: first deploy (installs kamal-proxy, starts PostGIS and the app).
2. `seed`: adds the launch destinations (unpublished).
3. `osm-import` with a destination slug, e.g. `makarska-riviera`.
4. `deploy`: deploys `main` again without a new commit.

Kamal connects to the server by IP address (`188.245.4.128`); the repository
variable `KAMAL_SERVER` overrides it.

## Jobs

Production uses Solid Queue for imports, classification after edits, price refreshes
and the recurring tasks (weekly OSM refresh and website check, daily automatic
listings, IndexNow submission and page view purge, hourly price quote purge). Run `bin/jobs`, or set `SOLID_QUEUE_IN_PUMA=1` to run it
inside Puma.

## Configuration

| Variable | Purpose |
|---|---|
| `ADMIN_USER`, `ADMIN_PASSWORD` | Admin sign-in on `/admin/login` (or credentials `admin.user` / `admin.password`). Required in production |
| `OVERPASS_URLS` | Overpass API endpoints, comma-separated (default: overpass-api.de, private.coffee, kumi.systems) |
| `MAP_TILE_URL` | Map tile template (default: OpenStreetMap's tile server) |
| `PRICE_PROVIDERS` | Price providers to use, e.g. `stay22` |
| `*_TRACKING_URL` | Affiliate tracking templates, see above |
| `STAY22_AID` | Stay22 affiliate id for automatic listings and the click-to-load map, see above |
| `GETYOURGUIDE_PARTNER_ID` | GetYourGuide partner id for the "Things to do" links (a repository *variable*; nothing rendered when unset), see above |
| `VIATOR_PID`, `VIATOR_MCID` | Viator affiliate ids for the "Things to do" links; both are needed (repository *variables*), see above |
| `STAY22_API_KEY` | Stay22 Direct Travel API key for prices (a repository *secret*), see Prices |
| `GOOGLE_SITE_VERIFICATION` | Google Search Console token: the `content` of its HTML-tag method, rendered as `<meta name="google-site-verification">`. A repository *variable*; nothing rendered when unset |
| `BING_SITE_VERIFICATION` | Bing Webmaster Tools token, rendered as `<meta name="msvalidate.01">`. A repository *variable*; nothing rendered when unset |
| `SITEMAP_EXCLUDE_WALKABLE` | `1` leaves "Short walk to the water" stays out of `sitemap.xml` (default: all published stays). A repository *variable* |
| `PAGE_VIEW_RETENTION_DAYS` | Days page views are kept before the daily purge (default 180, from `config/analytics.yml`). A repository *variable*, see Analytics |

The OpenStreetMap tile server is fine at low traffic, but read its
[usage policy](https://operations.osmfoundation.org/policies/tiles/) and switch to a
tile provider as traffic grows.

## Tests and checks

```bash
bundle exec rspec
bin/rubocop
bin/brakeman
```

The specs need PostGIS. OSM imports are tested against a fixture
(`spec/fixtures/files/overpass/sample_bay.json`), with no network access.

## Data and licences

- Map data © OpenStreetMap contributors, available under the
  [Open Database License](https://www.openstreetmap.org/copyright). The attribution
  appears in the site footer and on every map.
- Leaflet © Volodymyr Agafonkin, BSD-2-Clause (`vendor/assets/leaflet/LICENSE`).

## Later

- Price provider adapters, once a programme grants API access.
- Automatic matching of booking-site listings to properties (name + distance), or
  GIATA/Vervotech mapping at scale.
- Lakes mapped as multipolygon relations; OSM water-polygons import.
- Signals from review text ("across the road", "10 minutes to the beach").
