module Admin
  class CourtsController < BaseController
    skip_before_action :require_admin!, only: :index
    before_action :set_court, only: [ :edit, :update, :destroy ]

    def index
      raw_complex_id = params[:sports_complex_id].presence || params[:complex_id].presence
      @selected_complex_id = resolve_complex_filter!(raw_complex_id)
      return if performed?

      @sports_complexes = scoped_sports_complexes
      @sports = Sport.order(:name)

      courts_scope = scoped_courts
                       .includes(:sports_complex, :sport, :pricing_scheme)
                       .search_by_name(params[:name])
                       .by_sports_complex(@selected_complex_id)
                       .by_sport(params[:sport_id])
                       .order(:name)

      @pagy, @courts = pagy(courts_scope, limit: 10)
    end

    def new
      @court = Court.new
    end

    def create
      @court = Court.new(court_params)
      if @court.save
        redirect_to admin_courts_path, notice: "Cancha creada exitosamente."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit; end

    def update
      if @court.update(court_params)
        redirect_to admin_courts_path, notice: "Cancha actualizada exitosamente."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      if @court.destroy
        redirect_to admin_courts_path, notice: "Cancha eliminada."
      else
        redirect_to admin_courts_path, alert: @court.errors.full_messages.to_sentence.presence || "No se puede eliminar la cancha porque tiene reservas asociadas."
      end
    end

    private

    def set_court
      @court = Court.find(params[:id])
    end

    def court_params
      params.require(:court).permit(:name, :sports_complex_id, :sport_id, :surface_type, :is_active, :base_price, :pricing_scheme_id)
    end
  end
end
