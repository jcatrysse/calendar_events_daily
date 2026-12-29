require File.expand_path('../../test_helper', __FILE__)

class CalendarEventsDaily::CalendarHelperPatchTest < ActiveSupport::TestCase
  def setup
    User.current = nil
    @calendar = Redmine::Helpers::Calendar.new(Date.new(2026, 10, 1), :en, :month)
  end

  def test_issue_is_shown_on_every_day_from_start_to_due_date
    issue = Issue.new(:subject => 'span', :start_date => Date.new(2026, 10, 5), :due_date => Date.new(2026, 10, 9))
    @calendar.events = [issue]

    (Date.new(2026, 10, 5)..Date.new(2026, 10, 9)).each do |day|
      assert_equal [issue], @calendar.events_on(day), "missing on #{day}"
    end
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 4))
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 10))
  end

  def test_issue_without_due_date_is_only_shown_on_its_start_date
    issue = Issue.new(:subject => 'open end', :start_date => Date.new(2026, 10, 5))
    @calendar.events = [issue]

    assert_equal [issue], @calendar.events_on(Date.new(2026, 10, 5))
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 6))
  end

  def test_issue_without_start_date_is_only_shown_on_its_due_date
    issue = Issue.new(:subject => 'no start', :due_date => Date.new(2026, 10, 9))
    @calendar.events = [issue]

    assert_equal [issue], @calendar.events_on(Date.new(2026, 10, 9))
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 8))
  end

  def test_versions_are_shown_on_their_date
    version = Version.new(:name => 'v', :effective_date => Date.new(2026, 10, 7))
    @calendar.events = [version]

    assert_equal [version], @calendar.events_on(Date.new(2026, 10, 7))
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 8))
  end

  def test_version_is_shown_from_the_start_of_its_issues_to_its_date
    # behaviour since upstream 0.0.1, kept: Version#start_date is the earliest start date of its issues
    # (open question for Jan in docs/REDMINE7-MIGRATION.md)
    version = Version.new(:name => 'v', :effective_date => Date.new(2026, 10, 7))
    version.instance_variable_set(:@start_date, Date.new(2026, 10, 5))
    @calendar.events = [version]

    (Date.new(2026, 10, 5)..Date.new(2026, 10, 7)).each do |day|
      assert_equal [version], @calendar.events_on(day), "missing on #{day}"
    end
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 4))
  end

  def test_versions_look_up_the_start_of_their_issues_in_one_query
    versions = Array.new(3) do |n|
      version = Version.generate!(:name => "v#{n}", :effective_date => Date.new(2026, 10, 7))
      # the earliest start date counts, an issue without one does not
      [nil, Date.new(2026, 10, 6), Date.new(2026, 10, 6 - n)].each do |date|
        Issue.generate!(:project => version.project, :fixed_version => version, :start_date => date)
      end
      version
    end
    empty = Version.generate!(:name => 'no issues', :effective_date => Date.new(2026, 10, 7))
    undated = Version.generate!(:name => 'no date')
    Issue.generate!(:project => undated.project, :fixed_version => undated, :start_date => Date.new(2026, 10, 1))
    events = (versions + [empty, undated]).map {|version| Version.find(version.id)}

    queries = []
    subscriber = ->(*, payload) { queries << payload[:sql] if payload[:sql].match?(/MIN\(/i) }
    ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { @calendar.events = events }

    assert_equal 1, queries.size, queries.join("\n")
    assert_equal [versions[2]], @calendar.events_on(Date.new(2026, 10, 4))
    assert_equal versions[1..2], @calendar.events_on(Date.new(2026, 10, 5))
    assert_equal versions, @calendar.events_on(Date.new(2026, 10, 6))
    assert_equal versions + [empty], @calendar.events_on(Date.new(2026, 10, 7))
    assert_equal [], @calendar.events_on(Date.new(2026, 10, 1))
  end

  def test_issue_is_listed_once_per_day
    issue = Issue.new(:subject => 'one day', :start_date => Date.new(2026, 10, 5), :due_date => Date.new(2026, 10, 5))
    @calendar.events = [issue]

    assert_equal [issue], @calendar.events_on(Date.new(2026, 10, 5))
  end

  def test_days_outside_the_calendar_are_not_indexed
    # due far ahead: the index must stay within the days the calendar shows
    issue = Issue.new(:subject => 'long', :start_date => Date.new(2026, 10, 20), :due_date => Date.new(2099, 12, 31))
    @calendar.events = [issue]

    days = @calendar.instance_variable_get(:@events_by_days).keys
    assert days.all? {|d| d >= @calendar.startdt && d <= @calendar.enddt}, "indexed #{days.min}..#{days.max}"
    assert_equal [issue], @calendar.events_on(@calendar.enddt)
    assert_equal [issue], @calendar.events_on(Date.new(2026, 10, 20))
  end

  def test_week_calendar
    calendar = Redmine::Helpers::Calendar.new(Date.new(2026, 10, 7), :en, :week)
    issue = Issue.new(:subject => 'week', :start_date => Date.new(2026, 9, 1), :due_date => Date.new(2026, 12, 1))
    calendar.events = [issue]

    calendar.format_month.each do |day|
      assert_equal [issue], calendar.events_on(day)
    end
  end

  def test_setting_events_again_replaces_the_index
    issue = Issue.new(:subject => 'span', :start_date => Date.new(2026, 10, 5), :due_date => Date.new(2026, 10, 9))
    other = Issue.new(:subject => 'other', :start_date => Date.new(2026, 10, 12), :due_date => Date.new(2026, 10, 14))
    @calendar.events = [issue]
    @calendar.events = [issue, other]

    assert_equal [issue], @calendar.events_on(Date.new(2026, 10, 7))
    assert_equal [other], @calendar.events_on(Date.new(2026, 10, 13))
    assert_equal 1, @calendar.instance_variable_get(:@events_by_days)[Date.new(2026, 10, 7)].size
  end

  def test_without_title_widgets_marks_titled_tags
    html = '<strong>Assignee</strong>: <span role="img" class="avatar s13" title="Assignee">JS</span> ' \
           '<img src="/a.png" title="Gravatar" alt=""> <a href="/issues/1">x title="y"</a>'.html_safe
    result = CalendarEventsDaily.without_title_widgets(html)

    assert result.html_safe?
    assert_equal '<strong>Assignee</strong>: <span role="img" class="no-tooltip avatar s13" title="Assignee">JS</span> ' \
                 '<img class="no-tooltip" src="/a.png" title="Gravatar" alt=""> <a href="/issues/1">x title="y"</a>', result
  end

  def test_without_title_widgets_leaves_unsafe_strings_alone
    unsafe = '<span class="avatar" title="x"><script>alert(1)</script></span>'
    result = CalendarEventsDaily.without_title_widgets(unsafe)

    assert_not result.html_safe?
    assert_equal unsafe, result
  end
end
