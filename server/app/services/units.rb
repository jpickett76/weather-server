# NWS reports metric values. These turn them into US units and pass nil through.
module Units
  module_function

  def fahrenheit(celsius) = celsius && (celsius * 9.0 / 5 + 32).round
  def mph(kmh) = kmh && (kmh / 1.609344).round
  def miles(metres) = metres && (metres / 1609.344).round(1)
  def inches(mm) = mm && (mm / 25.4).round(2)
  def inches_of_mercury(pascals) = pascals && (pascals / 3386.389).round(2)
end
