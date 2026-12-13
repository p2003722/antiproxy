import localUnitTest from './LocalUnit.test';
import proxyURLParserTest from './ProxyURLParser.test';

export default function testsuite() {
  localUnitTest();
  proxyURLParserTest();
}