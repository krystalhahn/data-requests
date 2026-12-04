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
# no files without files (node.files)
# because nodes have a folder by default

# just no "file" BaseFileNodes
node_content_type = ContentType.objects.get_for_model(Node)

active_basefilenodes = BaseFileNode.objects.filter(
    target_content_type=node_content_type,
    target_object_id=OuterRef('pk'),
    deleted__isnull=True,
    purged__isnull=True,
)

active_file_objects = active_basefilenodes.filter(
    type__iregex=r'file$',
)

nodes_without_files = base_nodes.filter(
    ~Exists(active_file_objects)
)

nodes_without_files.count()

# both no addons or "file" BaseFileNodes
nodes_without_addons_files = base_nodes.filter(
    no_addons_condition,
    ~Exists(active_file_objects)
)

nodes_without_addons_files.count()

