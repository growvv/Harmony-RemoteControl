export interface HelloMessage {
  type: 'hello';
  deviceId: string;
  localHost: string;
  localPort: number;
}

export interface HelloAckMessage {
  type: 'helloAck';
  deviceId: string;
  token: string;
  forwardHost: string;
  forwardPort: number;
  dataHost: string;
  dataPort: number;
}

export interface OpenMessage {
  type: 'open';
  channelId: string;
}

export interface PingMessage {
  type: 'ping';
  t: number;
}

export interface PongMessage {
  type: 'pong';
  t: number;
}

export interface ChannelHelloMessage {
  type: 'channel';
  token: string;
  channelId: string;
}

export type ControlInboundMessage = HelloAckMessage | OpenMessage | PongMessage;

