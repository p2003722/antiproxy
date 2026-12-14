import localUnitTest from './LocalUnit.test';
import proxyURLParserTest from './ProxyURLParser.test';
import remoteProtocolTest from './RemoteProtocol.test';

export default function testsuite() {
  localUnitTest();
  proxyURLParserTest();
  remoteProtocolTest();
}