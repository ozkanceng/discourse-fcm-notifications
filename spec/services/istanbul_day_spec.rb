# frozen_string_literal: true
require 'rails_helper'

RSpec.describe DiscourseFcmNotifications::IstanbulDay do
  it 'renews at 00:00 in Istanbul, three hours before UTC midnight' do
    before_midnight = Time.utc(2026, 12, 12, 20, 59, 59)
    expect(described_class.key(before_midnight)).to eq('2026-12-12')
    expect(described_class.next_reset(before_midnight)).to eq(Time.utc(2026, 12, 12, 21))

    after_midnight = Time.utc(2026, 12, 12, 21)
    expect(described_class.key(after_midnight)).to eq('2026-12-13')
    expect(described_class.next_reset(after_midnight)).to eq(Time.utc(2026, 12, 13, 21))
  end

  it 'reads a time in any zone without changing it' do
    local = Time.new(2026, 12, 12, 23, 30, 0, '+03:00')
    expect(described_class.key(local)).to eq('2026-12-12')
    expect(local.utc_offset).to eq(3 * 3600)
  end

  it 'maps the reset of a slot back to the day it was reserved on' do
    new_reset = described_class.next_reset(Time.utc(2026, 12, 12, 10))
    expect(described_class.key(Time.at(new_reset.to_i - 86_400))).to eq('2026-12-12')
    # A token from before the switch reset at 00:00 UTC.
    old_reset = Time.utc(2026, 12, 13)
    expect(described_class.key(Time.at(old_reset.to_i - 86_400))).to eq('2026-12-12')
  end

  it 'gives the blackboard quota the same reset' do
    freeze_time Time.utc(2026, 12, 12, 22)
    lease = DiscourseFcmNotifications::BlackboardGeneration.new(
      topic_id: 1, language: 'tr', version: 5, fingerprint: 'f', user_id: 1,
    )
    expect(lease.reset_at).to eq(Time.utc(2026, 12, 13, 21))
    expect(lease.quota_key).to end_with(':2026-12-13')
  end
end
