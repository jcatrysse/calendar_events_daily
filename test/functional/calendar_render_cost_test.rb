require File.expand_path('../../test_helper', __FILE__)

# Each issue on the calendar is drawn on every day of its span; the work per issue (tooltip,
# CSS classes, link) must be done once per page, not once per day, and only the start and due
# day carry the full entry with its hidden tooltip (decision Jan 2026-10-15).
class CalendarEventsDaily::CalendarRenderCostTest < Redmine::ControllerTest
  tests CalendarsController

  module CountTooltips
    def render_issue_tooltip(issue)
      Thread.current[:calendar_events_daily_counts][:tooltip] += 1 if Thread.current[:calendar_events_daily_counts]
      super
    end
  end

  module CountCssClasses
    def css_classes(*args)
      Thread.current[:calendar_events_daily_counts][:css] += 1 if Thread.current[:calendar_events_daily_counts]
      super
    end
  end

  module CountIcons
    def sprite_icon(name, *args, **options)
      if Thread.current[:calendar_events_daily_counts] && %w[between bullet-go bullet-end bullet-go-end].include?(name)
        Thread.current[:calendar_events_daily_counts][:icons] += 1
      end
      super
    end
  end

  IssuesHelper.prepend CountTooltips
  IconsHelper.prepend CountIcons
  Issue.prepend CountCssClasses

  def setup
    travel_to Date.new(2026, 10, 14)
    User.current = nil
    Issue.where(:project_id => 1).update_all(:start_date => nil, :due_date => nil)
    @issue = Issue.generate!(:project_id => 1, :subject => 'Long issue', :assigned_to_id => 2,
                             :start_date => Date.new(2026, 10, 5), :due_date => Date.new(2026, 10, 9))
  end

  def teardown
    Thread.current[:calendar_events_daily_counts] = nil
  end

  def test_work_per_issue_does_not_grow_with_its_span
    short = counts_for_october
    @issue.update_columns(:due_date => Date.new(2026, 10, 24))
    long = counts_for_october

    assert_equal 5, short[:entries]
    assert_equal 20, long[:entries]
    assert_equal 1, short[:tooltip]
    assert_equal short[:tooltip], long[:tooltip], 'tooltip rendered once per issue, not per day'
    assert_equal short[:css], long[:css], 'css_classes computed once per issue, not per day'
    assert_equal short[:icons], long[:icons], 'icons of the days built once per page, not per day'
    assert_equal 2, short[:tips], 'hidden tooltips in the page: start and due day only'
    assert_equal short[:tips], long[:tips], 'hidden tooltips in the page do not grow with the span'
    puts "PERDAY #{(long[:html_size] - short[:html_size]) / 15}" if ENV['CED_DEBUG']
    assert_operator (long[:html_size] - short[:html_size]) / 15, :<, 500, 'an extra day in between costs less than 500 bytes of HTML'
  end

  def test_tooltips_add_no_title_widgets_per_day
    # Redmine's setupHoverTooltips builds a jQuery UI tooltip for every [title]:not(.no-tooltip) on the
    # page; inside the hidden issue tooltip (the assignee avatar) that would be one per day of every issue
    counts_for_october

    assert_select 'ul.cal span.tip [title]', :minimum => 1
    assert_select 'ul.cal span.tip [title]:not(.no-tooltip)', 0
    assert_select 'ul.cal span.tip .avatar.no-tooltip[title]', :count => 2
  end

  def test_tooltip_stays_escaped
    @issue.update_columns(:subject => 'Long issue <script>alert("x")</script> & "quotes"')
    counts_for_october

    assert_not_includes response.body, '<script>alert'
    assert_select 'ul.cal span.tip', :text => /<script>alert\("x"\)<\/script> & "quotes"/, :count => 2
    assert_select 'ul.cal div.issue.between', :text => /Long issue <script>alert/, :count => 3
  end

  private

  def counts_for_october
    Thread.current[:calendar_events_daily_counts] = {:tooltip => 0, :css => 0, :icons => 0}
    get :show, :params => {:project_id => 1, :year => 2026, :month => 10}
    assert_response :success
    counts = Thread.current[:calendar_events_daily_counts].dup
    Thread.current[:calendar_events_daily_counts] = nil
    counts[:entries] = css_select('ul.cal div.issue').count {|div| div.text.include?('Long issue')}
    counts[:tips] = css_select('ul.cal div.issue span.tip').count {|tip| tip.text.include?('Long issue')}
    counts[:html_size] = response.body.bytesize
    # start and due day: full entry with tooltip and the checkbox for the context menu
    assert_select 'ul.cal div.issue.hascontextmenu', :text => /Long issue/, :count => 2 do
      assert_select 'span.tip', :count => 2
      assert_select 'input[name=?][value=?]', 'ids[]', @issue.id.to_s, :count => 2
    end
    counts
  end
end
