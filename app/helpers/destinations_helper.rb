module DestinationsHelper
  SEAS = %w[adriatic aegean ionian tyrrhenian crete mediterranean].freeze

  # The colour family of a coast card ("Sea of Crete" → "crete").
  def sea_key(destination)
    name = destination.sea_name.to_s.downcase
    SEAS.find { |sea| name.include?(sea) } || "default"
  end

  # The destination's figures in two sentences a reader (or an AI assistant
  # quoting the page) can take as they are: how many stays are listed and how
  # many of them are in each waterfront category, with the thresholds.
  def destination_facts(destination)
    counts = destination.listed_counts
    total = counts.values.sum
    return if total.zero?

    config = Waterfront.config
    water = destination.sea_name.present? ? "the #{destination.sea_name}" : "the water"
    direct = counts.fetch("direct", 0)
    first = "Of the #{number_with_delimiter(total)} #{total == 1 ? 'stay' : 'stays'} we list in #{destination.name}, " +
            if direct.zero?
              "none is verified beachfront yet."
            else
              "#{number_with_delimiter(direct)} #{direct == 1 ? 'is' : 'are'} verified beachfront: within " \
                "#{config[:direct_max_m]} m of #{water}, no road in between and a mapped beach at the door."
            end
    rest = {
      "seafront" => "right on the water without a beach",
      "near" => "steps from the water (up to #{config[:near_max_m]} m)",
      "walkable" => "a short walk away (up to #{config[:walkable_max_m]} m)"
    }.filter_map { |category, text| "#{number_with_delimiter(counts[category])} #{text}" if counts[category].to_i.positive? }
    second = "The others: #{rest.to_sentence}." if rest.any?
    [ first, second ].compact.join(" ")
  end
end
