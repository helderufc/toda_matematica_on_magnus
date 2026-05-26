# Desliga o ParamsWrapper: nossos controllers já leem params top-level direto
# (ex.: params[:title], não params[:course][:title]).
ActiveSupport.on_load(:action_controller) do
  wrap_parameters format: []
end
