const fs = require('node:fs');
const path = require('node:path');

const file = path.join(process.argv[2], 'components/permissions/permission_request_manager.cc');
let source = fs.readFileSync(file, 'utf8');
const marker = '// TMB denies website notification requests without prompting.';
if (!source.includes(marker) &&
    !source.includes('  if (request->request_type() == RequestType::kNotifications) {\n    request->PermissionDenied();\n    return;\n  }')) {
  const anchor = '  if (base::CommandLine::ForCurrentProcess()->HasSwitch(\n          switches::kDenyPermissionPrompts)) {';
  if (!source.includes(anchor)) throw new Error('Cannot locate notification permission hook');
  source = source.replace(anchor, `  ${marker}\n  if (request->request_type() == RequestType::kNotifications) {\n    request->PermissionDenied();\n    return;\n  }\n\n${anchor}`);
  if (!source.includes('#include "components/permissions/request_type.h"')) {
    source = source.replace('#include "components/permissions/permission_request_manager.h"',
      '#include "components/permissions/permission_request_manager.h"\n#include "components/permissions/request_type.h"');
  }
  fs.writeFileSync(file, source);
}
console.log('TMB website notification permission requests are denied without prompting.');
