# frozen_string_literal: true

RSpec.describe ServiceMesh::Target do
  it "accepts each kind" do
    ServiceMesh::KINDS.each do |kind|
      expect(described_class.new(segments: %w[a], kind: kind).kind).to eq(kind)
    end
  end

  it "rejects an unknown kind" do
    expect { described_class.new(segments: %w[a], kind: :queue) }.to raise_error(ServiceMesh::KindMismatch)
  end

  it "coerces segments to frozen strings" do
    t = described_class.new(segments: [:a, 1], kind: :route)
    expect(t.segments).to eq(%w[a 1])
    expect(t.segments).to be_frozen
  end

  it "compares channels by segments and kind only" do
    a = described_class.new(segments: %w[x], kind: :route, metadata: {"k" => "1"})
    same = described_class.new(segments: %w[x], kind: :route)
    other_kind = described_class.new(segments: %w[x], kind: :topic)
    other_segments = described_class.new(segments: %w[x y], kind: :route)
    expect(a.same_channel?(same)).to be(true)
    expect(a.same_channel?(other_kind)).to be(false)
    expect(a.same_channel?(other_segments)).to be(false)
  end
end

RSpec.describe ServiceMesh::Message do
  let(:target) { ServiceMesh::Target.new(segments: %w[x], kind: :route) }

  it "forces a text payload to binary without changing its bytes" do
    m = described_class.new(target: target, payload: "héllo")
    expect(m.payload.encoding).to eq(Encoding::BINARY)
    expect(m.payload.bytesize).to eq(6)
  end

  it "leaves a binary payload as is" do
    raw = "\x00\xFF".b
    expect(described_class.new(target: target, payload: raw).payload).to eq(raw)
  end

  it "defaults to an empty payload and metadata" do
    m = described_class.new(target: target)
    expect([m.payload, m.metadata]).to eq(["", {}])
  end

  def message(metadata)
    described_class.new(target: target, metadata: metadata)
  end

  describe "#deadline" do
    it "parses DEADLINE_KEY" do
      m = message(ServiceMesh::DEADLINE_KEY => "2026-12-03T15:04:05.120000000Z")
      expect(m.deadline).to eq(Time.utc(2026, 12, 3, 15, 4, 5.12r))
    end

    it "is nil without DEADLINE_KEY" do
      expect(message({}).deadline).to be_nil
    end

    it "is nil when DEADLINE_KEY does not parse" do
      expect(message(ServiceMesh::DEADLINE_KEY => "soon").deadline).to be_nil
    end
  end

  describe "#expired?" do
    it "is true when DEADLINE_KEY has passed" do
      expect(message(ServiceMesh::DEADLINE_KEY => (Time.now - 1).utc.iso8601(9))).to be_expired
    end

    it "is false when DEADLINE_KEY is in the future" do
      expect(message(ServiceMesh::DEADLINE_KEY => (Time.now + 60).utc.iso8601(9))).not_to be_expired
    end

    it "is true when TIMEOUT_KEY is no more than DEADLINE_OFFSET_KEY" do
      equal = message(ServiceMesh::TIMEOUT_KEY => "50", ServiceMesh::DEADLINE_OFFSET_KEY => "50")
      less = message(ServiceMesh::TIMEOUT_KEY => "40", ServiceMesh::DEADLINE_OFFSET_KEY => "50")
      expect([equal, less]).to all(be_expired)
    end

    it "is false when TIMEOUT_KEY is more than DEADLINE_OFFSET_KEY" do
      expect(message(ServiceMesh::TIMEOUT_KEY => "51", ServiceMesh::DEADLINE_OFFSET_KEY => "50")).not_to be_expired
    end

    it "is false with neither DEADLINE_KEY nor TIMEOUT_KEY" do
      expect(message({})).not_to be_expired
    end
  end
end

RSpec.describe ServiceMesh::ServiceMap do
  it "defaults to no targets" do
    expect(described_class.new.targets).to eq([])
  end
end

RSpec.describe ServiceMesh::NoDeploymentGroup do
  it "names the missing key by default" do
    expect(described_class.new.message).to include(ServiceMesh::DEPLOYMENT_GROUP_KEY)
  end
end
