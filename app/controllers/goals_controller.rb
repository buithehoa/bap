# The user's goals for the current week. Never calls Strava; progress shows on the dashboard and the member page.
class GoalsController < ApplicationController
  before_action :set_goal, only: %i[ edit update destroy ]

  def index
    @goal = Goal.new
    set_week
  end

  def create
    @goal = Current.user.goals.new(goal_params)
    @goal.assign_attributes(starts_on: Goal.current_period.begin, ends_on: Goal.current_period.end)
    save_or_render :index
  end

  def edit
  end

  def update
    @goal.assign_attributes(goal_params)
    save_or_render :edit
  end

  def destroy
    @goal.destroy!
    redirect_to goals_path, notice: "#{@goal.activity_type.name} goal deleted.", status: :see_other
  end

  private
    def set_goal
      @goal = Current.user.goals.find(params[:id])
    end

    def set_week
      @period = Goal.current_period
      @goals = Goal.where(user: Current.user).for_period(@period).sort_by { |goal| goal.activity_type.sort_key }
    end

    def goal_params
      params.expect(goal: [ :activity_type_id, :target_cot, :target ])
    end

    def save_or_render(template)
      if @goal.save
        redirect_to goals_path, notice: "#{@goal.activity_type.name} goal saved."
      else
        set_week
        render template, status: :unprocessable_entity
      end
    rescue ActiveRecord::RecordNotUnique
      redirect_to goals_path, alert: "#{@goal.activity_type.name} already has a goal this week."
    end
end
