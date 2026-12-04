part of 'reader.dart';

class ReaderWithLoading extends StatefulWidget {
  const ReaderWithLoading({
    super.key,
    required this.id,
    required this.sourceKey,
    this.initialEp,
    this.initialPage,
    this.initialGroup,
  });

  final String id;

  final String sourceKey;

  final int? initialEp;

  final int? initialPage;
  final int? initialGroup;

  @override
  State<ReaderWithLoading> createState() => _ReaderWithLoadingState();
}

class _ReaderWithLoadingState
    extends LoadingState<ReaderWithLoading, ReaderProps> {
  @override
  Widget buildContent(BuildContext context, ReaderProps data) {
    return Reader(
      type: data.type,
      cid: data.cid,
      name: data.name,
      chapters: data.chapters,
      history: data.history,
      initialChapter: widget.initialEp ?? data.history.ep,
      initialPage: widget.initialPage ?? data.history.page,
      initialChapterGroup: widget.initialGroup ?? data.history.group,
      author: data.author,
      tags: data.tags,
    );
  }

  @override
  Future<Res<ReaderProps>> loadData() =>
      loadReaderProps(widget.id, widget.sourceKey);
}

Future<Res<ReaderProps>> loadReaderProps(String id, String sourceKey) async {
  var comicSource = ComicSource.find(sourceKey);
  var history = HistoryManager().find(id, ComicType.fromKey(sourceKey));
  if (comicSource == null) {
    var localComic = LocalManager().find(id, ComicType.fromKey(sourceKey));
    if (localComic == null) {
      return Res.error("comic not found");
    }
    return Res(
      ReaderProps(
        type: ComicType.fromKey(sourceKey),
        cid: id,
        name: localComic.title,
        chapters: localComic.chapters,
        history:
            history ?? History.fromModel(model: localComic, ep: 0, page: 0),
        author: localComic.subtitle,
        tags: localComic.tags,
      ),
    );
  } else {
    var comic = await comicSource.loadComicInfo!(id);
    if (comic.error) {
      return Res.fromErrorRes(comic);
    }
    return Res(
      ReaderProps(
        type: ComicType.fromKey(sourceKey),
        cid: id,
        name: comic.data.title,
        chapters: comic.data.chapters,
        history:
            history ?? History.fromModel(model: comic.data, ep: 0, page: 0),
        author: comic.data.findAuthor() ?? "",
        tags: comic.data.plainTags,
      ),
    );
  }
}

class ReaderProps {
  final ComicType type;

  final String cid;

  final String name;

  final ComicChapters? chapters;

  final History history;

  final String author;

  final List<String> tags;

  const ReaderProps({
    required this.type,
    required this.cid,
    required this.name,
    required this.chapters,
    required this.history,
    required this.author,
    required this.tags,
  });
}
