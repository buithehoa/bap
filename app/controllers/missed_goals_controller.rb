# Who reached and who missed their goals, one week per page, newest first. Never calls Strava.
class MissedGoalsController < ApplicationController
  def index
    @results = WeekResults.find(params[:week])
  end
end
