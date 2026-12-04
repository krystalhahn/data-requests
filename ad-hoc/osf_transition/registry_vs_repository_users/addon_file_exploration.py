from django.db.models import Exists, OuterRef
from django.db.models import Q

addon_fields = [
    field.name
    for field in Node._meta.get_fields()
    if field.name.startswith('addons_')
    and field.name != 'addons_osfstorage_node_settings'
]

no_addons_condition = Q()

for addon in addon_fields:
    no_addons_condition &= Q(**{f'{addon}__isnull': True})

base_nodes = Node.objects.filter(
    type='osf.node',
    deleted__isnull=True,
).exclude(spam_status__in=[1, 2])

base_nodes.count()

# both no addons or files
nodes_without_addons_files = base_nodes.filter(
    no_addons_condition,
    files__isnull=True,
)
nodes_without_addons_files.count()

# just no addons
nodes_without_addons = base_nodes.filter(
    no_addons_condition,
)

nodes_without_addons.count()

# just no files
nodes_without_files = base_nodes.filter(
    files__isnull=True,
)
nodes_without_files.count()