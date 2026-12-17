"""Health checks grouped by category.

Importing this package registers every check. Keep the imports in category order:
the registry order is the order checks run and render in.
"""

from . import startup as startup
from . import install as install
from . import environment as environment
from . import config as config
from . import plugins as plugins
from . import kde as kde
from . import dependencies as dependencies
from . import services as services
from . import resources as resources

__all__ = [
    "startup",
    "install",
    "environment",
    "config",
    "plugins",
    "kde",
    "dependencies",
    "services",
    "resources",
]
