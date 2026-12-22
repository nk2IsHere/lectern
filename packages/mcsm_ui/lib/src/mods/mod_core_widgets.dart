// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in packages/mcsm_mod_screens/lib/src/rfw/LICENSE.

// The widgets of [coreWidgets] as rfw 2.0.0 makes them in
// lib/src/flutter/core_widgets.dart. rfw has them in one map with Icon, which
// makes an IconData from a screen's text. Flutter's release build refuses that,
// as it packs only the icons that the code has as constants.
// ignore_for_file: deprecated_member_use, the copy keeps rfw's arguments
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';
import 'package:rfw/rfw.dart';

final Map<String, LocalWidgetBuilder> modCoreWidgets = {
  'Align': (BuildContext context, DataSource source) {
    return AnimatedAlign(
      duration: ArgumentDecoders.duration(source, ['duration'], context),
      curve: ArgumentDecoders.curve(source, ['curve'], context),
      alignment:
          ArgumentDecoders.alignment(source, ['alignment']) ?? Alignment.center,
      widthFactor: source.v<double>(['widthFactor']),
      heightFactor: source.v<double>(['heightFactor']),
      onEnd: source.voidHandler(['onEnd']),
      child: source.optionalChild(['child']),
    );
  },

  'AspectRatio': (BuildContext context, DataSource source) {
    return AspectRatio(
      aspectRatio: source.v<double>(['aspectRatio']) ?? 1.0,
      child: source.optionalChild(['child']),
    );
  },

  'Center': (BuildContext context, DataSource source) {
    return Center(
      widthFactor: source.v<double>(['widthFactor']),
      heightFactor: source.v<double>(['heightFactor']),
      child: source.optionalChild(['child']),
    );
  },

  'Column': (BuildContext context, DataSource source) {
    return Column(
      mainAxisAlignment:
          ArgumentDecoders.enumValue<MainAxisAlignment>(
            MainAxisAlignment.values,
            source,
            ['mainAxisAlignment'],
          ) ??
          MainAxisAlignment.start,
      mainAxisSize:
          ArgumentDecoders.enumValue<MainAxisSize>(
            MainAxisSize.values,
            source,
            ['mainAxisSize'],
          ) ??
          MainAxisSize.max,
      crossAxisAlignment:
          ArgumentDecoders.enumValue<CrossAxisAlignment>(
            CrossAxisAlignment.values,
            source,
            ['crossAxisAlignment'],
          ) ??
          CrossAxisAlignment.center,
      textDirection: ArgumentDecoders.enumValue<TextDirection>(
        TextDirection.values,
        source,
        ['textDirection'],
      ),
      verticalDirection:
          ArgumentDecoders.enumValue<VerticalDirection>(
            VerticalDirection.values,
            source,
            ['verticalDirection'],
          ) ??
          VerticalDirection.down,
      textBaseline: ArgumentDecoders.enumValue<TextBaseline>(
        TextBaseline.values,
        source,
        ['textBaseline'],
      ),
      children: source.childList(['children']),
    );
  },

  'Expanded': (BuildContext context, DataSource source) {
    return Expanded(
      flex: source.v<int>(['flex']) ?? 1,
      child: source.child(['child']),
    );
  },

  'Flexible': (BuildContext context, DataSource source) {
    return Flexible(
      flex: source.v<int>(['flex']) ?? 1,
      fit:
          ArgumentDecoders.enumValue<FlexFit>(FlexFit.values, source, [
            'fit',
          ]) ??
          FlexFit.loose,
      child: source.child(['child']),
    );
  },

  'FittedBox': (BuildContext context, DataSource source) {
    return FittedBox(
      fit:
          ArgumentDecoders.enumValue<BoxFit>(BoxFit.values, source, ['fit']) ??
          BoxFit.contain,
      alignment:
          ArgumentDecoders.alignment(source, ['alignment']) ?? Alignment.center,
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.none,
      child: source.optionalChild(['child']),
    );
  },

  'FractionallySizedBox': (BuildContext context, DataSource source) {
    return FractionallySizedBox(
      alignment:
          ArgumentDecoders.alignment(source, ['alignment']) ?? Alignment.center,
      widthFactor: source.v<double>(['widthFactor']),
      heightFactor: source.v<double>(['heightFactor']),
      child: source.child(['child']),
    );
  },

  'GridView': (BuildContext context, DataSource source) {
    return GridView.builder(
      scrollDirection:
          ArgumentDecoders.enumValue<Axis>(Axis.values, source, [
            'scrollDirection',
          ]) ??
          Axis.vertical,
      reverse: source.v<bool>(['reverse']) ?? false,
      // controller,
      primary: source.v<bool>(['primary']),
      // physics,
      shrinkWrap: source.v<bool>(['shrinkWrap']) ?? false,
      padding: ArgumentDecoders.edgeInsets(source, ['padding']),
      gridDelegate:
          ArgumentDecoders.gridDelegate(source, ['gridDelegate']) ??
          const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2),
      itemBuilder: (BuildContext context, int index) =>
          source.child(['children', index]),
      itemCount: source.length(['children']),
      addAutomaticKeepAlives:
          source.v<bool>(['addAutomaticKeepAlives']) ?? true,
      addRepaintBoundaries: source.v<bool>(['addRepaintBoundaries']) ?? true,
      addSemanticIndexes: source.v<bool>(['addSemanticIndexes']) ?? true,
      cacheExtent: source.v<double>(['cacheExtent']),
      semanticChildCount: source.v<int>(['semanticChildCount']),
      dragStartBehavior:
          ArgumentDecoders.enumValue<DragStartBehavior>(
            DragStartBehavior.values,
            source,
            ['dragStartBehavior'],
          ) ??
          DragStartBehavior.start,
      keyboardDismissBehavior:
          ArgumentDecoders.enumValue<ScrollViewKeyboardDismissBehavior>(
            ScrollViewKeyboardDismissBehavior.values,
            source,
            ['keyboardDismissBehavior'],
          ) ??
          ScrollViewKeyboardDismissBehavior.manual,
      restorationId: source.v<String>(['restorationId']),
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.hardEdge,
    );
  },

  'IntrinsicHeight': (BuildContext context, DataSource source) {
    return IntrinsicHeight(child: source.optionalChild(['child']));
  },

  'IntrinsicWidth': (BuildContext context, DataSource source) {
    return IntrinsicWidth(
      stepWidth: source.v<double>(['width']),
      stepHeight: source.v<double>(['height']),
      child: source.optionalChild(['child']),
    );
  },

  'ListView': (BuildContext context, DataSource source) {
    return ListView.builder(
      scrollDirection:
          ArgumentDecoders.enumValue<Axis>(Axis.values, source, [
            'scrollDirection',
          ]) ??
          Axis.vertical,
      reverse: source.v<bool>(['reverse']) ?? false,
      // ScrollController? controller,
      primary: source.v<bool>(['primary']),
      // ScrollPhysics? physics,
      shrinkWrap: source.v<bool>(['shrinkWrap']) ?? false,
      padding: ArgumentDecoders.edgeInsets(source, ['padding']),
      itemExtent: source.v<double>(['itemExtent']),
      prototypeItem: source.optionalChild(['prototypeItem']),
      itemCount: source.length(['children']),
      itemBuilder: (BuildContext context, int index) =>
          source.child(['children', index]),
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.hardEdge,
      addAutomaticKeepAlives:
          source.v<bool>(['addAutomaticKeepAlives']) ?? true,
      addRepaintBoundaries: source.v<bool>(['addRepaintBoundaries']) ?? true,
      addSemanticIndexes: source.v<bool>(['addSemanticIndexes']) ?? true,
      cacheExtent: source.v<double>(['cacheExtent']),
      semanticChildCount: source.v<int>(['semanticChildCount']),
      dragStartBehavior:
          ArgumentDecoders.enumValue<DragStartBehavior>(
            DragStartBehavior.values,
            source,
            ['dragStartBehavior'],
          ) ??
          DragStartBehavior.start,
      keyboardDismissBehavior:
          ArgumentDecoders.enumValue<ScrollViewKeyboardDismissBehavior>(
            ScrollViewKeyboardDismissBehavior.values,
            source,
            ['keyboardDismissBehavior'],
          ) ??
          ScrollViewKeyboardDismissBehavior.manual,
      restorationId: source.v<String>(['restorationId']),
    );
  },

  'Padding': (BuildContext context, DataSource source) {
    return AnimatedPadding(
      duration: ArgumentDecoders.duration(source, ['duration'], context),
      curve: ArgumentDecoders.curve(source, ['curve'], context),
      padding:
          ArgumentDecoders.edgeInsets(source, ['padding']) ?? EdgeInsets.zero,
      onEnd: source.voidHandler(['onEnd']),
      child: source.optionalChild(['child']),
    );
  },

  'Positioned': (BuildContext context, DataSource source) {
    return AnimatedPositionedDirectional(
      duration: ArgumentDecoders.duration(source, ['duration'], context),
      curve: ArgumentDecoders.curve(source, ['curve'], context),
      start: source.v<double>(['start']),
      top: source.v<double>(['top']),
      end: source.v<double>(['end']),
      bottom: source.v<double>(['bottom']),
      width: source.v<double>(['width']),
      height: source.v<double>(['height']),
      onEnd: source.voidHandler(['onEnd']),
      child: source.child(['child']),
    );
  },

  'Row': (BuildContext context, DataSource source) {
    return Row(
      mainAxisAlignment:
          ArgumentDecoders.enumValue<MainAxisAlignment>(
            MainAxisAlignment.values,
            source,
            ['mainAxisAlignment'],
          ) ??
          MainAxisAlignment.start,
      mainAxisSize:
          ArgumentDecoders.enumValue<MainAxisSize>(
            MainAxisSize.values,
            source,
            ['mainAxisSize'],
          ) ??
          MainAxisSize.max,
      crossAxisAlignment:
          ArgumentDecoders.enumValue<CrossAxisAlignment>(
            CrossAxisAlignment.values,
            source,
            ['crossAxisAlignment'],
          ) ??
          CrossAxisAlignment.center,
      textDirection: ArgumentDecoders.enumValue<TextDirection>(
        TextDirection.values,
        source,
        ['textDirection'],
      ),
      verticalDirection:
          ArgumentDecoders.enumValue<VerticalDirection>(
            VerticalDirection.values,
            source,
            ['verticalDirection'],
          ) ??
          VerticalDirection.down,
      textBaseline: ArgumentDecoders.enumValue<TextBaseline>(
        TextBaseline.values,
        source,
        ['textBaseline'],
      ),
      children: source.childList(['children']),
    );
  },
  // #enddocregion Row

  'SingleChildScrollView': (BuildContext context, DataSource source) {
    return SingleChildScrollView(
      scrollDirection:
          ArgumentDecoders.enumValue<Axis>(Axis.values, source, [
            'scrollDirection',
          ]) ??
          Axis.vertical,
      reverse: source.v<bool>(['reverse']) ?? false,
      padding: ArgumentDecoders.edgeInsets(source, ['padding']),
      primary: source.v<bool>(['primary']) ?? true,
      dragStartBehavior:
          ArgumentDecoders.enumValue<DragStartBehavior>(
            DragStartBehavior.values,
            source,
            ['dragStartBehavior'],
          ) ??
          DragStartBehavior.start,
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.hardEdge,
      restorationId: source.v<String>(['restorationId']),
      keyboardDismissBehavior:
          ArgumentDecoders.enumValue<ScrollViewKeyboardDismissBehavior>(
            ScrollViewKeyboardDismissBehavior.values,
            source,
            ['keyboardDismissBehavior'],
          ) ??
          ScrollViewKeyboardDismissBehavior.manual,
      // ScrollPhysics? physics,
      // ScrollController? controller,
      child: source.optionalChild(['child']),
    );
  },

  'SizedBox': (BuildContext context, DataSource source) {
    return SizedBox(
      width: source.v<double>(['width']),
      height: source.v<double>(['height']),
      child: source.optionalChild(['child']),
    );
  },

  'SizedBoxExpand': (BuildContext context, DataSource source) {
    return SizedBox.expand(child: source.optionalChild(['child']));
  },

  'SizedBoxShrink': (BuildContext context, DataSource source) {
    return SizedBox.shrink(child: source.optionalChild(['child']));
  },

  'Spacer': (BuildContext context, DataSource source) {
    return Spacer(flex: source.v<int>(['flex']) ?? 1);
  },

  'Stack': (BuildContext context, DataSource source) {
    return Stack(
      alignment:
          ArgumentDecoders.alignment(source, ['alignment']) ??
          AlignmentDirectional.topStart,
      textDirection: ArgumentDecoders.enumValue<TextDirection>(
        TextDirection.values,
        source,
        ['textDirection'],
      ),
      fit:
          ArgumentDecoders.enumValue<StackFit>(StackFit.values, source, [
            'fit',
          ]) ??
          StackFit.loose,
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.hardEdge,
      children: source.childList(['children']),
    );
  },

  'Wrap': (BuildContext context, DataSource source) {
    return Wrap(
      direction:
          ArgumentDecoders.enumValue<Axis>(Axis.values, source, [
            'direction',
          ]) ??
          Axis.horizontal,
      alignment:
          ArgumentDecoders.enumValue<WrapAlignment>(
            WrapAlignment.values,
            source,
            ['alignment'],
          ) ??
          WrapAlignment.start,
      spacing: source.v<double>(['spacing']) ?? 0.0,
      runAlignment:
          ArgumentDecoders.enumValue<WrapAlignment>(
            WrapAlignment.values,
            source,
            ['runAlignment'],
          ) ??
          WrapAlignment.start,
      runSpacing: source.v<double>(['runSpacing']) ?? 0.0,
      crossAxisAlignment:
          ArgumentDecoders.enumValue<WrapCrossAlignment>(
            WrapCrossAlignment.values,
            source,
            ['crossAxisAlignment'],
          ) ??
          WrapCrossAlignment.start,
      textDirection: ArgumentDecoders.enumValue<TextDirection>(
        TextDirection.values,
        source,
        ['textDirection'],
      ),
      verticalDirection:
          ArgumentDecoders.enumValue<VerticalDirection>(
            VerticalDirection.values,
            source,
            ['verticalDirection'],
          ) ??
          VerticalDirection.down,
      clipBehavior:
          ArgumentDecoders.enumValue<Clip>(Clip.values, source, [
            'clipBehavior',
          ]) ??
          Clip.none,
      children: source.childList(['children']),
    );
  },
};
