# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# The activity types goals can be set for, and the Strava types that count toward
# each. Existing databases got them from a migration, so a change here needs one too.
{
  "run" => [ "Run", "km", %w[ Run TrailRun VirtualRun ] ],
  "ride" => [ "Ride", "km", %w[ Ride MountainBikeRide GravelRide EBikeRide EMountainBikeRide VirtualRide Velomobile Handcycle ] ],
  "swim" => [ "Swim", "km", %w[ Swim ] ],
  "strength" => [ "Strength", "h", %w[ WeightTraining ] ],
  "yoga" => [ "Yoga", "h", %w[ Yoga ] ]
}.each do |code, (name, unit, strava_types)|
  activity_type = ActivityType.find_or_create_by!(code: code) { |type| type.assign_attributes(name: name, unit: unit) }
  strava_types.each do |provider_type|
    ProviderActivityType.find_or_create_by!(provider: "strava", provider_type: provider_type) { |type| type.activity_type = activity_type }
  end
end
