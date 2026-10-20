# Geometry for the pace chart: plain SVG drawn on the server, time running left to
# right, so there's no charting library to load.
module CockpitHelper
  CHART = { width: 640, height: 240, left: 34, right: 12, top: 12, bottom: 30 }.freeze

  # A y-axis maximum that splits into four round gridline steps.
  Y_MAXES = [ 4, 8, 12, 16, 20, 40, 80, 120, 160, 200, 400, 800 ].freeze

  def chart_y_max(points)
    highest = points.flat_map { |point| [ point.you, point.median, point.top ] }.max.to_f
    Y_MAXES.find { |candidate| candidate >= highest } || (highest / 4).ceil * 4
  end

  def chart_x(index, count)
    inner = CHART[:width] - CHART[:left] - CHART[:right]
    CHART[:left] + (count <= 1 ? 0 : inner * index.to_f / (count - 1))
  end

  def chart_y(value, y_max)
    inner = CHART[:height] - CHART[:top] - CHART[:bottom]
    (CHART[:top] + inner * (1 - value.to_f / y_max)).round(1)
  end

  def chart_polyline(points, y_max, &value)
    points.each_with_index.map { |point, index| "#{chart_x(index, points.size).round(1)},#{chart_y(value.call(point), y_max)}" }.join(" ")
  end

  # Every Nth label so they never overlap.
  def chart_label_every(count)
    count > 14 ? 4 : (count > 7 ? 2 : 1)
  end

  def pace_label(date, per)
    per == "month" ? date.strftime("%b %Y") : date.strftime("%b %-d")
  end
end
