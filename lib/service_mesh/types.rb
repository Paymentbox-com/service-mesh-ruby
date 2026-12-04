# frozen_string_literal: true

require "time"

module ServiceMesh
  KINDS = %i[route topic].freeze

  # The configuration key the specification defines. Everything else belongs
  # to a transport. DEPLOYMENT_GROUP_KEY is runtime configuration, and nothing
  # else carries it.
  DEPLOYMENT_GROUP_KEY = "deployment_group"

  # The Endpoint and Subscriber consumer_group value that requests no group.
  CONSUMER_GROUP_NONE = "none"

  # Metadata keys that start with RESERVED_PREFIX belong to transports and
  # protocol layers, and application code does not set them. A key a
  # transport defines for itself continues with the transport's name, such as
  # "Mesh-Nats-". A transport may use any of the keys below, and one that does
  # follows the meaning and format given here.
  RESERVED_PREFIX = "Mesh-"

  # Set by the serving transport on a reply when the Endpoint's handler
  # failed. The value is the failure's text.
  HANDLER_ERROR_KEY = "Mesh-Handler-Error"

  # Set by the requesting transport on a request. The value is how long the
  # caller waits for the reply, as a whole number of milliseconds.
  TIMEOUT_KEY = "Mesh-Timeout"

  # Set by the requesting transport on a request. The value is how much
  # earlier than the timeout the handler's deadline falls, as a whole number
  # of milliseconds. Absent means 0.
  DEADLINE_OFFSET_KEY = "Mesh-Deadline-Offset"

  # Set by the receiving transport on a message it hands to a handler. The
  # value is when the handler's result stops mattering, in RFC 3339 with
  # fractional seconds. For a request it is the arrival time plus the
  # timeout, minus the offset when the request carries one.
  DEADLINE_KEY = "Mesh-Deadline"

  # Set by the receiving transport on a message it hands to a handler. The
  # value is which delivery of the message this is, starting at 1. It is
  # absent when the transport does not track deliveries.
  DELIVERY_ATTEMPT_KEY = "Mesh-Delivery-Attempt"

  # Set by the publisher or caller. The value is an ID that stays the same
  # when the same message is sent again, so handlers can recognize repeats.
  MESSAGE_ID_KEY = "Mesh-Message-Id"

  # Identifies a receiving channel on the mesh. A transport assembles the
  # segments into its own address; that string never leaves the transport.
  # Metadata holds addressing and the default transport settings for the
  # target, and never a deployment group or consumer group.
  #
  # A transport reads each of its settings from the first of these that has a
  # value: the per-call options of request or publish, the Endpoint's or
  # Subscriber's metadata, the Target's metadata, and the transport's own
  # default.
  Target = Data.define(:segments, :kind, :metadata) do
    def initialize(segments:, kind:, metadata: {})
      raise KindMismatch, "kind must be one of #{KINDS.inspect}, got #{kind.inspect}" unless KINDS.include?(kind)

      super(segments: Array(segments).map(&:to_s).freeze, kind: kind, metadata: metadata.to_h.freeze)
    end

    # Same channel: same segments and kind. Metadata is configuration.
    def same_channel?(other)
      segments == other.segments && kind == other.kind
    end
  end

  # Every Target reachable over one transport.
  ServiceMap = Data.define(:targets) do
    def initialize(targets: [])
      super(targets: Array(targets).freeze)
    end
  end

  # What travels between services. Payload is always BINARY encoded. Metadata
  # keys that start with RESERVED_PREFIX belong to transports and protocol
  # layers.
  Message = Data.define(:target, :metadata, :payload) do
    def initialize(target:, metadata: {}, payload: "")
      super(target: target, metadata: metadata.to_h.freeze, payload: payload.to_s.b.freeze)
    end

    # The handler's deadline from DEADLINE_KEY, as a Time, or nil when the
    # message has none or it does not parse.
    def deadline
      value = metadata[DEADLINE_KEY]
      value && Time.iso8601(value)
    rescue ArgumentError
      nil
    end

    # Whether the message's deadline has passed. A message with DEADLINE_KEY
    # compares it with now. A request about to be sent, with TIMEOUT_KEY and
    # no DEADLINE_KEY, is expired when its timeout is no more than its
    # DEADLINE_OFFSET_KEY, because its handler's deadline would fall before
    # the request arrived.
    def expired?
      if (d = deadline)
        return Time.now >= d
      end
      timeout = Integer(metadata[TIMEOUT_KEY].to_s, 10, exception: false)
      return false if timeout.nil?
      timeout <= Integer(metadata.fetch(DEADLINE_OFFSET_KEY, "0"), 10, exception: false).to_i
    end
  end

  # A route target paired with a handler that returns a Message.
  #
  # consumer_group names the logical group the endpoint joins. When it is nil
  # or empty, the runtime's deployment group applies. CONSUMER_GROUP_NONE means
  # no group, so every instance handles every message. Any other value names
  # the group, and one handler in that group handles each message.
  #
  # Metadata holds transport settings for the endpoint, which override the
  # target's.
  Endpoint = Data.define(:target, :consumer_group, :metadata, :handler) do
    def initialize(target:, handler:, consumer_group: nil, metadata: {})
      super(target: target, consumer_group: consumer_group, metadata: metadata.to_h.freeze, handler: handler)
    end
  end

  # A topic target paired with a handler whose return value is ignored.
  # consumer_group has the same meaning as on Endpoint. Metadata holds
  # transport settings for the subscriber, which override the target's.
  Subscriber = Data.define(:target, :consumer_group, :metadata, :handler) do
    def initialize(target:, handler:, consumer_group: nil, metadata: {})
      super(target: target, consumer_group: consumer_group, metadata: metadata.to_h.freeze, handler: handler)
    end
  end
end
