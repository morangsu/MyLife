part of 'cloud_sync_page.dart';

/// 云同步页主体 UI 转发（实现见 cloud_sync_page_sections_body.dart）。
extension CloudSyncPageSections on _CloudSyncPageState {
  Widget buildPageImpl(BuildContext context) => CloudSyncPageSectionsBody(this).buildPageImpl(context);
}
